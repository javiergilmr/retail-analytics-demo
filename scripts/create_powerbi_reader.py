"""Create or update the read-only Power BI role (sql/security/01_powerbi_reader.sql).

Usage: .venv\\Scripts\\python scripts\\create_powerbi_reader.py

Connects with the PG* variables in .env and sets the role's password from
POWERBI_PASSWORD, also in .env. The password is never printed.
"""
import os
import sys
from pathlib import Path

import psycopg
from dotenv import load_dotenv
from psycopg import sql

ROOT = Path(__file__).resolve().parents[1]


def main() -> int:
    load_dotenv(ROOT / ".env")
    password = os.environ.get("POWERBI_PASSWORD")
    if not password:
        print("POWERBI_PASSWORD is not set in .env", file=sys.stderr)
        return 1

    ddl = (ROOT / "sql" / "security" / "01_powerbi_reader.sql").read_text(encoding="utf-8")
    with psycopg.connect() as conn:  # one transaction, committed on success
        conn.execute("SET LOCAL log_statement = 'none'")  # keep the password out of the server log
        conn.execute(ddl)
        conn.execute(sql.SQL("ALTER ROLE powerbi_reader PASSWORD {}").format(sql.Literal(password)))
    print("Role powerbi_reader is ready (read-only on gold and dq).")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
