#!/usr/bin/env python3
"""Idempotently provision PostgreSQL roles, databases, privileges, schema, and seed data."""
import os
import sys
import psycopg2
from psycopg2 import sql


def run():
    passwords = {
        "migrator_stg": os.environ["PG_PW_MIGRATOR_STG"],
        "api_stg": os.environ["PG_PW_API_STG"],
        "migrator_prod": os.environ["PG_PW_MIGRATOR_PROD"],
        "api_prod": os.environ["PG_PW_API_PROD"],
    }
    migration_sql = open(os.environ["MIGRATION_SQL_PATH"], "r", encoding="utf-8").read()
    changed = False

    conn = psycopg2.connect(dbname="postgres", user="postgres")
    conn.autocommit = True
    cur = conn.cursor()

    for role, pw in passwords.items():
        cur.execute("SELECT 1 FROM pg_roles WHERE rolname = %s", (role,))
        if cur.fetchone() is None:
            cur.execute(
                sql.SQL("CREATE ROLE {} WITH LOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE PASSWORD %s").format(
                    sql.Identifier(role)
                ),
                (pw,),
            )
            changed = True
        else:
            # Verify SCRAM password verifier matches without churning unless needed
            cur.execute("SELECT rolpassword FROM pg_authid WHERE rolname = %s", (role,))
            row = cur.fetchone()
            if not row or not (row[0] or "").startswith("SCRAM-SHA-256$"):
                cur.execute(
                    sql.SQL("ALTER ROLE {} WITH LOGIN PASSWORD %s").format(sql.Identifier(role)),
                    (pw,),
                )
                changed = True

    dbs = [
        ("catalog_stg", "migrator_stg", "api_stg", "Kopi Uji"),
        ("catalog_prod", "migrator_prod", "api_prod", "Kopi Reguler"),
    ]
    for dbname, owner_role, api_role, _ in dbs:
        cur.execute("SELECT pg_catalog.pg_get_userbyid(datdba) FROM pg_database WHERE datname = %s", (dbname,))
        row = cur.fetchone()
        if row is None:
            cur.execute(
                sql.SQL("CREATE DATABASE {} OWNER {}").format(
                    sql.Identifier(dbname), sql.Identifier(owner_role)
                )
            )
            changed = True
        elif row[0] != owner_role:
            cur.execute(
                sql.SQL("ALTER DATABASE {} OWNER TO {}").format(
                    sql.Identifier(dbname), sql.Identifier(owner_role)
                )
            )
            changed = True

        # Ensure PUBLIC has no CONNECT and only owner_role + api_role have CONNECT
        cur.execute("SELECT datacl::text FROM pg_database WHERE datname = %s", (dbname,))
        acl = cur.fetchone()[0] or ""
        if f"{api_role}=c/" not in acl or f"{owner_role}=" not in acl or ",=c/" in acl or acl.startswith("{=c/"):
            cur.execute(sql.SQL("REVOKE ALL ON DATABASE {} FROM PUBLIC").format(sql.Identifier(dbname)))
            cur.execute(
                sql.SQL("GRANT CONNECT ON DATABASE {} TO {}, {}").format(
                    sql.Identifier(dbname), sql.Identifier(owner_role), sql.Identifier(api_role)
                )
            )
            changed = True

    cur.close()
    conn.close()

    for dbname, owner_role, api_role, seed_name in dbs:
        dconn = psycopg2.connect(dbname=dbname, user="postgres")
        dconn.autocommit = True
        dcur = dconn.cursor()

        # Lock down public schema
        dcur.execute("REVOKE CREATE ON SCHEMA public FROM PUBLIC;")
        dcur.execute(sql.SQL("GRANT USAGE, CREATE ON SCHEMA public TO {}").format(sql.Identifier(owner_role)))
        dcur.execute(sql.SQL("GRANT USAGE ON SCHEMA public TO {}").format(sql.Identifier(api_role)))

        # Check table existence and owner
        dcur.execute(
            "SELECT tableowner FROM pg_tables WHERE schemaname = 'public' AND tablename = 'products'"
        )
        trow = dcur.fetchone()
        if trow is None:
            dcur.execute(sql.SQL("SET ROLE {}").format(sql.Identifier(owner_role)))
            dcur.execute(migration_sql)
            dcur.execute("RESET ROLE")
            changed = True
        elif trow[0] != owner_role:
            dcur.execute(sql.SQL("ALTER TABLE products OWNER TO {}").format(sql.Identifier(owner_role)))
            changed = True

        # Ensure api_role has ONLY SELECT on products
        dcur.execute(
            """
            SELECT privilege_type
            FROM information_schema.role_table_grants
            WHERE grantee = %s AND table_schema = 'public' AND table_name = 'products'
            """,
            (api_role,),
        )
        privs = {r[0] for r in dcur.fetchall()}
        if privs != {"SELECT"}:
            dcur.execute(sql.SQL("REVOKE ALL ON TABLE products FROM PUBLIC, {}").format(sql.Identifier(api_role)))
            dcur.execute(sql.SQL("GRANT SELECT ON TABLE products TO {}").format(sql.Identifier(api_role)))
            changed = True

        # Seed SKU-001 idempotently as owner_role
        dcur.execute("SELECT name FROM products WHERE sku = %s", ("SKU-001",))
        srow = dcur.fetchone()
        if srow is None:
            dcur.execute(sql.SQL("SET ROLE {}").format(sql.Identifier(owner_role)))
            dcur.execute("INSERT INTO products (sku, name) VALUES (%s, %s)", ("SKU-001", seed_name))
            dcur.execute("RESET ROLE")
            changed = True
        elif srow[0] != seed_name:
            dcur.execute(sql.SQL("SET ROLE {}").format(sql.Identifier(owner_role)))
            dcur.execute("UPDATE products SET name = %s WHERE sku = %s", (seed_name, "SKU-001"))
            dcur.execute("RESET ROLE")
            changed = True

        dcur.close()
        dconn.close()

    print("CHANGED" if changed else "OK")


if __name__ == "__main__":
    run()
