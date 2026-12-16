"""Minimal FastAPI catalog service with TLS PostgreSQL support and structured UTC logging."""

from contextlib import asynccontextmanager
from datetime import datetime, timezone
import json
import logging
import sys
import time
import uuid

from fastapi import FastAPI, HTTPException, Request, Response
from fastapi.responses import JSONResponse

from catalog_api.db import CatalogStore, DbSettings, PostgresCatalogStore

APP_VERSION = "0.1.0"


def _configure_logger() -> logging.Logger:
    logger = logging.getLogger("catalog_api.access")
    if not logger.handlers:
        handler = logging.StreamHandler(sys.stdout)
        handler.setFormatter(logging.Formatter("%(message)s"))
        logger.addHandler(handler)
    else:
        for handler in logger.handlers:
            if isinstance(handler, logging.StreamHandler):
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

    @application.middleware("http")
    async def request_logging_middleware(request: Request, call_next):
        request_id = request.headers.get("X-Request-ID") or str(uuid.uuid4())
        start = time.perf_counter()
        status_code = 500
        try:
            response = await call_next(request)
            status_code = response.status_code
        except Exception:
            duration_ms = round((time.perf_counter() - start) * 1000, 2)
            _emit_log(logger, request_id, request.method, request.url.path, 500, duration_ms)
            raise
        duration_ms = round((time.perf_counter() - start) * 1000, 2)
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
