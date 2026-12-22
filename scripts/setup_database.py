"""Create a platform database and everything it needs before the first load.

Usage: .venv\\Scripts\\python scripts\\setup_database.py --database retail_demo

Connects with the PG* variables in .env. Creates the database if it doesn't exist, then
applies the Bronze, audit and data-quality DDL, and the empty gold and dq schemas that
the Power BI role needs. Safe to re-run: it never drops or empties anything.
"""
import argparse
from pathlib import Path

import psycopg
from dotenv import load_dotenv
from psycopg import sql

ROOT = Path(__file__).resolve().parents[1]
DDL = ["sql/bronze/00_schemas.sql", "sql/bronze/01_ops_ingestion_log.sql", "sql/bronze/02_bronze_tables.sql",
       "sql/ops/02_dq_results.sql"]


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--database", required=True)
    name = parser.parse_args().database
    load_dotenv(ROOT / ".env")

    with psycopg.connect(dbname="postgres", autocommit=True) as conn:
        if conn.execute("SELECT 1 FROM pg_database WHERE datname = %s", (name,)).fetchone():
            print(f"Database {name} already exists.")
        else:
            conn.execute(sql.SQL("CREATE DATABASE {}").format(sql.Identifier(name)))
            print(f"Database {name} created.")

    with psycopg.connect(dbname=name) as conn:      # one transaction
        for path in DDL:
            conn.execute((ROOT / path).read_text(encoding="utf-8"))
            print(f"Applied {path}")
        conn.execute("CREATE SCHEMA IF NOT EXISTS gold")
        conn.execute("CREATE SCHEMA IF NOT EXISTS dq")
    print("Ready. Next: load Bronze, then run scripts/create_powerbi_reader.py and dbt build.")


if __name__ == "__main__":
    main()
