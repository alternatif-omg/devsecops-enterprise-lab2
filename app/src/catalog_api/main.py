"""Minimal FastAPI catalog service with TLS PostgreSQL support and structured UTC logging."""

from collections import defaultdict
from contextlib import asynccontextmanager
from datetime import datetime, timezone
import json
import logging
import os
import sys
import threading
import time
import uuid

from fastapi import FastAPI, HTTPException, Request, Response
from fastapi.responses import PlainTextResponse

from catalog_api.db import CatalogStore, DbSettings, PostgresCatalogStore

APP_VERSION = "0.3.0"
_LATENCY_BUCKETS = (0.005, 0.01, 0.025, 0.05, 0.1, 0.25, 0.5, 1.0, 2.5)


class _MetricsRegistry:
    """Thread-safe in-process Prometheus exposition metrics."""

    def __init__(self) -> None:
        self._lock = threading.Lock()
        self.req_counts: dict[tuple[str, str, str], int] = defaultdict(int)
        self.bucket_counts: dict[float, int] = {b: 0 for b in _LATENCY_BUCKETS}
        self.lat_count: int = 0
        self.lat_sum: float = 0.0

    def observe(self, method: str, path: str, status_code: int, duration_s: float) -> None:
        route = "/products/{sku}" if path.startswith("/products/") else path
        with self._lock:
            self.req_counts[(method, route, str(status_code))] += 1
            for bound in _LATENCY_BUCKETS:
                if duration_s <= bound:
                    self.bucket_counts[bound] += 1
            self.lat_count += 1
            self.lat_sum += duration_s

    def render(self, version: str, pool_max: int) -> str:
        with self._lock:
            lines = [
                "# HELP catalog_app_info Static application version metadata.",
                "# TYPE catalog_app_info gauge",
                f'catalog_app_info{{version="{version}"}} 1',
                "# HELP catalog_db_pool_max Configured maximum PostgreSQL pool connections.",
                "# TYPE catalog_db_pool_max gauge",
                f"catalog_db_pool_max {pool_max}",
                "# HELP catalog_http_requests_total Total HTTP requests handled by catalog API.",
                "# TYPE catalog_http_requests_total counter",
            ]
            for (method, route, status), count in sorted(self.req_counts.items()):
                lines.append(
                    f'catalog_http_requests_total{{method="{method}",path="{route}",status="{status}"}} {count}'
                )
            lines.extend(
                [
                    "# HELP catalog_http_request_duration_seconds HTTP request latency in seconds.",
                    "# TYPE catalog_http_request_duration_seconds histogram",
                ]
            )
            for bound in _LATENCY_BUCKETS:
                lines.append(
                    f'catalog_http_request_duration_seconds_bucket{{le="{bound}"}} {self.bucket_counts[bound]}'
                )
            lines.append(
                f'catalog_http_request_duration_seconds_bucket{{le="+Inf"}} {self.lat_count}'
            )
            lines.append(f"catalog_http_request_duration_seconds_sum {self.lat_sum:.6f}")
            lines.append(f"catalog_http_request_duration_seconds_count {self.lat_count}")
        return "\n".join(lines) + "\n"


def _configure_logger() -> logging.Logger:
    logger = logging.getLogger("catalog_api.access")
    if not logger.handlers:
        handler = logging.StreamHandler(sys.stdout)
        handler.setFormatter(logging.Formatter("%(message)s"))
        logger.addHandler(handler)
    else:
        for handler in logger.handlers:
            if isinstance(handler, logging.StreamHandler):
                if getattr(handler.stream, "closed", False):
                    handler.stream = sys.stdout
                else:
                    handler.setStream(sys.stdout)
    logger.setLevel(logging.INFO)
    logger.propagate = False
    return logger


def create_app(store: CatalogStore | None = None) -> FastAPI:
    """Create the FastAPI application with an optional injected store for testing."""
    logger = _configure_logger()

    @asynccontextmanager
    async def lifespan(application: FastAPI):
        owns_store = store is None
        application.state.store = store or PostgresCatalogStore(DbSettings.from_env())
        try:
            yield
        finally:
            if owns_store:
                application.state.store.close()

    application = FastAPI(title="Catalog API", version=APP_VERSION, lifespan=lifespan)
    metrics = _MetricsRegistry()

    @application.middleware("http")
    async def request_logging_middleware(request: Request, call_next):
        request_id = request.headers.get("X-Request-ID") or str(uuid.uuid4())
        start = time.perf_counter()
        status_code = 500
        try:
            response = await call_next(request)
            status_code = response.status_code
        except Exception:
            duration_s = time.perf_counter() - start
            duration_ms = round(duration_s * 1000, 2)
            metrics.observe(request.method, request.url.path, 500, duration_s)
            _emit_log(logger, request_id, request.method, request.url.path, 500, duration_ms)
            raise
        duration_s = time.perf_counter() - start
        duration_ms = round(duration_s * 1000, 2)
        if request.url.path != "/metrics":
            metrics.observe(request.method, request.url.path, status_code, duration_s)
        response.headers["X-Request-ID"] = request_id
        response.headers["X-App-Version"] = APP_VERSION
        _emit_log(logger, request_id, request.method, request.url.path, status_code, duration_ms)
        return response

    @application.get("/livez")
    def livez() -> dict[str, str]:
        return {"status": "ok"}

    @application.get("/readyz")
    def readyz(response: Response) -> dict[str, str]:
        try:
            application.state.store.ping()
        except Exception as exc:
            logger.warning(
                json.dumps(
                    {
                        "timestamp": _utc_now(),
                        "level": "WARNING",
                        "event": "readyz_failed",
                        "error_type": type(exc).__name__,
                    },
                    separators=(",", ":"),
                )
            )
            response.status_code = 503
            return {"status": "not ready"}
        return {"status": "ready"}

    @application.get("/products/{sku}")
    def get_product(sku: str) -> dict[str, str]:
        try:
            product = application.state.store.get_product(sku)
        except Exception as exc:
            logger.error(
                json.dumps(
                    {
                        "timestamp": _utc_now(),
                        "level": "ERROR",
                        "event": "db_query_failed",
                        "error_type": type(exc).__name__,
                    },
                    separators=(",", ":"),
                )
            )
            raise HTTPException(status_code=503, detail="Database unavailable") from None
        if product is None:
            raise HTTPException(status_code=404, detail="Product not found")
        return product

    @application.get("/metrics", response_class=PlainTextResponse)
    def get_metrics(request: Request) -> PlainTextResponse:
        if "x-forwarded-host" in request.headers:
            raise HTTPException(status_code=403, detail="Metrics are internal-only")
        try:
            pool_max = int(os.environ.get("DB_POOL_MAX", "3"))
        except ValueError:
            pool_max = 3
        return PlainTextResponse(
            metrics.render(APP_VERSION, pool_max),
            media_type="text/plain; version=0.0.4; charset=utf-8",
        )

    return application


def _utc_now() -> str:
    return datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%S.%fZ")


def _emit_log(
    logger: logging.Logger,
    request_id: str,
    method: str,
    path: str,
    status_code: int,
    duration_ms: float,
) -> None:
    logger.info(
        json.dumps(
            {
                "timestamp": _utc_now(),
                "level": "INFO",
                "request_id": request_id,
                "method": method,
                "path": path,
                "status_code": status_code,
                "duration_ms": duration_ms,
            },
            separators=(",", ":"),
        )
    )


app = create_app()
