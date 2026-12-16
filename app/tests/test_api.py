"""Automated contract and logging tests for the catalog API."""

from datetime import datetime
import json
from fastapi.testclient import TestClient

from catalog_api.db import DbSettings
from catalog_api.main import APP_VERSION, create_app


class FakeCatalogStore:
    """In-memory catalog store supporting simulated database outages."""

    def __init__(self, items: dict[str, str], connected: bool = True) -> None:
        self.items = items
        self.connected = connected

    def ping(self) -> None:
        if not self.connected:
            raise ConnectionError("postgresql://api_stg:super-secret-pw@10.77.30.10:5432/catalog_stg")

    def get_product(self, sku: str) -> dict[str, str] | None:
        if not self.connected:
            raise ConnectionError("host=10.77.30.10 password=super-secret-pw dbname=catalog_stg")
        name = self.items.get(sku)
        if name is None:
            return None
        return {"sku": sku, "name": name}

    def close(self) -> None:
        return None


def test_livez_and_readyz_healthy() -> None:
    store = FakeCatalogStore({"SKU-001": "Kopi Uji"}, connected=True)
    with TestClient(create_app(store=store)) as client:
        live = client.get("/livez")
        ready = client.get("/readyz")

    assert live.status_code == 200
    assert live.json() == {"status": "ok"}
    assert live.headers["X-App-Version"] == APP_VERSION
    assert live.headers["X-Request-ID"]

    assert ready.status_code == 200
    assert ready.json() == {"status": "ready"}


def test_product_found_and_not_found() -> None:
    store = FakeCatalogStore({"SKU-001": "Kopi Uji"}, connected=True)
    with TestClient(create_app(store=store)) as client:
        found = client.get("/products/SKU-001", headers={"X-Request-ID": "req-found-1"})
        missing = client.get("/products/SKU-999", headers={"X-Request-ID": "req-missing-1"})

    assert found.status_code == 200
    assert found.json() == {"sku": "SKU-001", "name": "Kopi Uji"}
    assert found.headers["X-Request-ID"] == "req-found-1"

    assert missing.status_code == 404
    assert missing.json() == {"detail": "Product not found"}
    assert missing.headers["X-Request-ID"] == "req-missing-1"


def test_database_disconnected_returns_503_while_livez_stays_200() -> None:
    store = FakeCatalogStore({"SKU-001": "Kopi Uji"}, connected=False)
    with TestClient(create_app(store=store)) as client:
        live = client.get("/livez")
        ready = client.get("/readyz")
        product = client.get("/products/SKU-001")

    assert live.status_code == 200
    assert ready.status_code == 503
    assert ready.json() == {"status": "not ready"}

    assert product.status_code == 503
    assert product.json() == {"detail": "Database unavailable"}


def test_structured_utc_logs_omit_credentials(capsys) -> None:
    store = FakeCatalogStore({"SKU-001": "Kopi Uji"}, connected=True)
    with TestClient(create_app(store=store)) as client:
        client.get("/products/SKU-001", headers={"X-Request-ID": "req-log-ok"})
        store.connected = False
        client.get("/readyz", headers={"X-Request-ID": "req-log-down"})
        client.get("/products/SKU-001", headers={"X-Request-ID": "req-log-503"})

    raw_output = capsys.readouterr().out
    assert "super-secret-pw" not in raw_output
    assert "postgresql://" not in raw_output
    assert "10.77.30.10" not in raw_output

    records = [json.loads(line) for line in raw_output.strip().splitlines()]
    access_logs = [r for r in records if "status_code" in r]
    assert len(access_logs) == 3

    for entry in access_logs:
        assert entry["timestamp"].endswith("Z")
        datetime.fromisoformat(entry["timestamp"].replace("Z", "+00:00"))
        assert entry["request_id"].startswith("req-log-")
        assert isinstance(entry["duration_ms"], float)
        assert entry["duration_ms"] >= 0

    assert [(r["request_id"], r["status_code"]) for r in access_logs] == [
        ("req-log-ok", 200),
        ("req-log-down", 503),
        ("req-log-503", 503),
    ]


def test_db_settings_pool_limit(monkeypatch) -> None:
    from psycopg.conninfo import conninfo_to_dict

    monkeypatch.setenv("PGHOST", "db-01.lab.internal")
    monkeypatch.setenv("PGDATABASE", "catalog_stg")
    monkeypatch.setenv("PGUSER", "api_stg")
    monkeypatch.setenv("PGPASSWORD", "placeholder-test-only")
    settings = DbSettings.from_env()
    assert settings.max_pool_size == 3
    assert settings.sslmode == "verify-full"
    parsed = conninfo_to_dict(settings.build_conninfo())
    assert parsed["options"] == "-c statement_timeout=2000"


def test_metrics_endpoint_exposes_prometheus_text_and_blocks_forwarded() -> None:
    store = FakeCatalogStore({"SKU-001": "Kopi Uji"}, connected=True)
    with TestClient(create_app(store=store)) as client:
        client.get("/products/SKU-001")
        client.get("/products/SKU-999")
        internal = client.get("/metrics")
        proxied = client.get("/metrics", headers={"X-Forwarded-Host": "staging.lab.test"})

    assert internal.status_code == 200
    assert 'catalog_app_info{version="0.3.0"} 1' in internal.text
    assert "catalog_db_pool_max 3" in internal.text
    assert 'catalog_http_requests_total{method="GET",path="/products/{sku}",status="200"} 1' in internal.text
    assert 'catalog_http_requests_total{method="GET",path="/products/{sku}",status="404"} 1' in internal.text
    assert "catalog_http_request_duration_seconds_bucket" in internal.text
    assert proxied.status_code == 403
