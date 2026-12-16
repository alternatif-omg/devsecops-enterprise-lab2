"""Database access and configuration helpers for the catalog API."""

from dataclasses import dataclass
import os
from typing import Protocol
from psycopg.conninfo import make_conninfo
from psycopg_pool import ConnectionPool


@dataclass(frozen=True)
class DbSettings:
    """PostgreSQL connection settings read from environment variables."""

    host: str
    port: int
    dbname: str
    user: str
    password: str
    sslmode: str
    sslrootcert: str | None
    max_pool_size: int = 3
    connect_timeout: int = 2

    @classmethod
    def from_env(cls) -> "DbSettings":
        max_size = int(os.environ.get("DB_POOL_MAX", "3"))
        if max_size < 1 or max_size > 10:
            raise ValueError("DB_POOL_MAX must be between 1 and 10")
        return cls(
            host=os.environ.get("PGHOST", "db-01.lab.internal"),
            port=int(os.environ.get("PGPORT", "5432")),
            dbname=os.environ.get("PGDATABASE", "catalog_stg"),
            user=os.environ.get("PGUSER", "api_stg"),
            password=os.environ.get("PGPASSWORD", ""),
            sslmode=os.environ.get("PGSSLMODE", "verify-full"),
            sslrootcert=os.environ.get("PGSSLROOTCERT") or None,
            max_pool_size=max_size,
            connect_timeout=int(os.environ.get("PGCONNECT_TIMEOUT", "2")),
        )

    def build_conninfo(self) -> str:
        kwargs: dict[str, str | int] = {
            "host": self.host,
            "port": self.port,
            "dbname": self.dbname,
            "user": self.user,
            "password": self.password,
            "sslmode": self.sslmode,
            "connect_timeout": self.connect_timeout,
            "options": "-c statement_timeout=2000",
        }
        if self.sslrootcert:
            kwargs["sslrootcert"] = self.sslrootcert
        return make_conninfo(**kwargs)


class CatalogStore(Protocol):
    """Abstract store contract for health checks and product lookups."""

    def ping(self) -> None: ...
    def get_product(self, sku: str) -> dict[str, str] | None: ...
    def close(self) -> None: ...


class PostgresCatalogStore:
    """Thread-safe pooled PostgreSQL catalog store."""

    def __init__(self, settings: DbSettings) -> None:
        self._pool = ConnectionPool(
            conninfo=settings.build_conninfo(),
            min_size=0,
            max_size=settings.max_pool_size,
            timeout=float(settings.connect_timeout),
            open=True,
        )

    def ping(self) -> None:
        with self._pool.connection() as conn:
            with conn.cursor() as cur:
                cur.execute("SELECT 1")
                cur.fetchone()

    def get_product(self, sku: str) -> dict[str, str] | None:
        with self._pool.connection() as conn:
            with conn.cursor() as cur:
                cur.execute(
                    "SELECT sku, name FROM products WHERE sku = %s",
                    (sku,),
                )
                row = cur.fetchone()
        if row is None:
            return None
        return {"sku": str(row[0]), "name": str(row[1])}

    def close(self) -> None:
        self._pool.close()
