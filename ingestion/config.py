"""Runtime configuration for the ingestion package.

Database credentials are never defined here: psycopg reads the standard libpq
environment variables (PGHOST, PGPORT, PGDATABASE, PGUSER, PGPASSWORD). For local
development they are loaded from the git-ignored `.env` file at the repo root.
Variables already set in the environment take precedence over `.env`.
"""
from __future__ import annotations

import os
from pathlib import Path

from dotenv import load_dotenv

PACKAGE_DIR = Path(__file__).resolve().parent
REPO_ROOT = PACKAGE_DIR.parent

load_dotenv(REPO_ROOT / ".env", override=False)

RAW_DATA_DIR = Path(os.environ.get("RAW_DATA_DIR", REPO_ROOT / "data" / "synthetic" / "demo"))
MANIFEST_PATH = PACKAGE_DIR / "manifest.toml"
LOG_DIR = REPO_ROOT / "logs"

REQUIRED_ENV_VARS = ("PGHOST", "PGPORT", "PGDATABASE", "PGUSER", "PGPASSWORD")


def check_env() -> None:
    """Fail fast with a clear message if any connection variable is missing."""
    missing = [name for name in REQUIRED_ENV_VARS if not os.environ.get(name)]
    if missing:
        raise SystemExit(
            f"Missing environment variables: {', '.join(missing)}. "
            "Copy .env.example to .env and fill in the values."
        )
