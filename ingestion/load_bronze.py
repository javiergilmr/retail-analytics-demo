"""Load the raw CSV source files into the Bronze schema of the database named by `PGDATABASE`.

Usage (from the repository root, with the project venv):

    .venv\\Scripts\\python -m ingestion.load_bronze                  # load every file in the manifest
    .venv\\Scripts\\python -m ingestion.load_bronze --tables product coupon
    .venv\\Scripts\\python -m ingestion.load_bronze --dry-run        # validate only, write nothing
    .venv\\Scripts\\python -m ingestion.load_bronze --force          # reload even if unchanged

Per file:
  1. Register the attempt in ops.ingestion_log (status 'running').
  2. Pre-checks: the bronze table has the expected columns, the file exists, the
     header matches the manifest exactly; compute SHA-256, size and data row count.
  3. Idempotency: if the table's current successful load has the same SHA-256
     (and the table is not empty), mark the attempt 'skipped'.
  4. In ONE transaction: COPY the file into a temp staging table (row numbers
     assigned in file order), TRUNCATE the bronze table, INSERT from staging
     with lineage columns, reconcile row counts, and commit. Any error rolls the
     table back to its previous state.
  5. Close the log row as 'success' or 'failed' (with the error message).

Source files are opened read-only and never modified.
"""
from __future__ import annotations

import argparse
import csv
import hashlib
import logging
import subprocess
import sys
import time
import tomllib
import uuid
from dataclasses import dataclass
from datetime import datetime
from pathlib import Path

import psycopg
from psycopg import sql

from . import config

log = logging.getLogger("load_bronze")

BLOCK_SIZE = 8 * 1024 * 1024  # bytes per read when hashing / streaming to COPY
LINEAGE_COLUMNS = ("_batch_id", "_source_file", "_source_row_number", "_loaded_at")


# --------------------------------------------------------------------------- model

@dataclass(frozen=True)
class SourceSpec:
    table: str
    file: str
    header: tuple[str, ...]

    @property
    def columns(self) -> tuple[str, ...]:
        return tuple(h.lower() for h in self.header)

    @property
    def target(self) -> str:
        return f"bronze.{self.table}"


@dataclass(frozen=True)
class FileFacts:
    size_bytes: int
    sha256: str
    data_rows: int
    has_carriage_returns: bool


@dataclass(frozen=True)
class Result:
    table: str
    status: str
    rows: int | None = None
    seconds: float = 0.0


class LoadError(Exception):
    """A pre-check or reconciliation failure (as opposed to an unexpected crash)."""


# --------------------------------------------------------------------------- files

def read_manifest(path: Path) -> list[SourceSpec]:
    with path.open("rb") as fh:
        data = tomllib.load(fh)
    return [SourceSpec(e["table"], e["file"], tuple(e["header"])) for e in data["sources"]]


def inspect_file(path: Path, spec: SourceSpec) -> FileFacts:
    """Validate the header and compute checksum, size and data row count in one pass."""
    with path.open("r", encoding="utf-8", newline="") as fh:
        header = tuple(next(csv.reader(fh), []))
    if header != spec.header:
        raise LoadError(f"Header mismatch in {spec.file}: expected {list(spec.header)}, found {list(header)}")

    digest = hashlib.sha256()
    size = newlines = quotes = carriage_returns = 0
    last_byte = b""
    with path.open("rb") as fh:
        while block := fh.read(BLOCK_SIZE):
            digest.update(block)
            size += len(block)
            newlines += block.count(b"\n")
            quotes += block.count(b'"')
            carriage_returns += block.count(b"\r")
            last_byte = block[-1:]

    if quotes:
        # Quoted fields may contain embedded newlines: count records with a CSV parser instead.
        with path.open("r", encoding="utf-8", newline="") as fh:
            lines = sum(1 for _ in csv.reader(fh))
    else:
        lines = newlines + (1 if last_byte not in (b"", b"\n") else 0)

    return FileFacts(size, digest.hexdigest(), lines - 1, carriage_returns > 0)


def loader_version() -> str:
    """Short git commit of the loader code, suffixed '-dirty' if tracked files have changes."""
    try:
        def git(*args: str) -> str:
            return subprocess.run(["git", *args], cwd=config.REPO_ROOT, capture_output=True,
                                  text=True, check=True).stdout.strip()
        commit = git("rev-parse", "--short", "HEAD")
        dirty = git("status", "--porcelain", "--untracked-files=no")
        return commit + ("-dirty" if dirty else "")
    except (OSError, subprocess.CalledProcessError):
        return "unknown"


# --------------------------------------------------------------------------- database

def check_target_columns(meta: psycopg.Connection, spec: SourceSpec) -> None:
    rows = meta.execute(
        "SELECT column_name FROM information_schema.columns "
        "WHERE table_schema = 'bronze' AND table_name = %s ORDER BY ordinal_position",
        (spec.table,),
    ).fetchall()
    actual = tuple(r[0] for r in rows)
    expected = spec.columns + LINEAGE_COLUMNS
    if not actual:
        raise LoadError(f"Table {spec.target} does not exist. Apply sql/bronze/*.sql first.")
    if actual != expected:
        raise LoadError(f"Column drift in {spec.target}: expected {list(expected)}, found {list(actual)}")


def is_current_load(meta: psycopg.Connection, spec: SourceSpec, sha256: str) -> bool:
    row = meta.execute(
        "SELECT file_sha256 FROM ops.v_bronze_current_load WHERE target_table = %s", (spec.target,)
    ).fetchone()
    if row is None or row[0] != sha256:
        return False
    has_rows = meta.execute(
        sql.SQL("SELECT EXISTS (SELECT 1 FROM {})").format(sql.Identifier("bronze", spec.table))
    ).fetchone()[0]
    return bool(has_rows)


def log_start(meta: psycopg.Connection, run_id: uuid.UUID, spec: SourceSpec, version: str) -> uuid.UUID:
    try:
        return meta.execute(
            "INSERT INTO ops.ingestion_log (run_id, target_table, source_file, loader_version) "
            "VALUES (%s, %s, %s, %s) RETURNING batch_id",
            (run_id, spec.target, spec.file, version),
        ).fetchone()[0]
    except psycopg.errors.UniqueViolation:
        raise LoadError(
            f"Another load of {spec.target} is marked 'running'. If no loader is running, a previous run "
            "crashed: inspect ops.ingestion_log WHERE status = 'running' and mark that row 'failed'."
        ) from None


def log_finish(meta: psycopg.Connection, batch_id: uuid.UUID, status: str, facts: FileFacts | None = None,
               rows_loaded: int | None = None, error: str | None = None) -> None:
    meta.execute(
        "UPDATE ops.ingestion_log SET status = %s, file_size_bytes = %s, file_sha256 = %s, rows_in_file = %s, "
        "rows_loaded = %s, error_message = %s, finished_at = now() WHERE batch_id = %s",
        (status,
         facts.size_bytes if facts else None,
         facts.sha256 if facts else None,
         facts.data_rows if facts else None,
         rows_loaded, error, batch_id),
    )


def load_file(spec: SourceSpec, path: Path, facts: FileFacts, batch_id: uuid.UUID) -> int:
    """Full refresh of one bronze table in a single transaction. Returns rows inserted."""
    cols = sql.SQL(", ").join(map(sql.Identifier, spec.columns))
    col_defs = sql.SQL(", ").join(sql.SQL("{} text").format(sql.Identifier(c)) for c in spec.columns)
    target = sql.Identifier("bronze", spec.table)

    with psycopg.connect() as conn, conn.cursor() as cur:  # commits on success, rolls back on error
        cur.execute(sql.SQL(
            "CREATE TEMP TABLE stg ({}, _source_row_number bigint GENERATED ALWAYS AS IDENTITY) ON COMMIT DROP"
        ).format(col_defs))

        copy_stmt = sql.SQL("COPY stg ({}) FROM STDIN WITH (FORMAT csv, HEADER true, ENCODING 'UTF8')").format(cols)
        with cur.copy(copy_stmt) as copy, path.open("rb") as fh:
            while block := fh.read(BLOCK_SIZE):
                copy.write(block)
        copied = cur.rowcount
        if copied < 0:
            copied = cur.execute("SELECT count(*) FROM stg").fetchone()[0]

        cur.execute(sql.SQL("TRUNCATE {}").format(target))
        cur.execute(
            sql.SQL("INSERT INTO {t} ({cols}, _batch_id, _source_file, _source_row_number, _loaded_at) "
                    "SELECT {cols}, %s, %s, _source_row_number, now() FROM stg").format(t=target, cols=cols),
            (batch_id, spec.file),
        )
        inserted = cur.rowcount

        if not (copied == inserted == facts.data_rows):
            raise LoadError(f"Row count mismatch for {spec.file}: file={facts.data_rows:,}, "
                            f"copied={copied:,}, inserted={inserted:,}")

        if facts.has_carriage_returns:
            # CRLF files: make sure no value kept a stray carriage return (R-14).
            cond = sql.SQL(" OR ").join(sql.SQL("strpos({}, chr(13)) > 0").format(sql.Identifier(c))
                                        for c in spec.columns)
            stray = cur.execute(sql.SQL("SELECT count(*) FROM {} WHERE {}").format(target, cond)).fetchone()[0]
            if stray:
                raise LoadError(f"{stray:,} rows in {spec.target} contain a carriage return after COPY")
    return inserted


# --------------------------------------------------------------------------- orchestration

def process(meta: psycopg.Connection, spec: SourceSpec, run_id: uuid.UUID, version: str,
            force: bool, dry_run: bool) -> Result:
    path = config.RAW_DATA_DIR / spec.file
    started = time.monotonic()

    if dry_run:
        try:
            check_target_columns(meta, spec)
            if not path.is_file():
                raise LoadError(f"File not found: {path}")
            facts = inspect_file(path, spec)
            would_skip = not force and is_current_load(meta, spec, facts.sha256)
            status = "would-skip" if would_skip else "would-load"
            log.info("%-17s %-10s rows=%s sha256=%s", spec.table, status, f"{facts.data_rows:,}", facts.sha256[:12])
            return Result(spec.table, status, facts.data_rows, time.monotonic() - started)
        except Exception as exc:  # noqa: BLE001 - report and continue with the next file
            log.error("%-17s failed: %s", spec.table, exc)
            return Result(spec.table, "failed", None, time.monotonic() - started)

    try:
        batch_id = log_start(meta, run_id, spec, version)
    except LoadError as exc:
        log.error("%-17s not started: %s", spec.table, exc)
        return Result(spec.table, "failed")

    facts: FileFacts | None = None
    try:
        check_target_columns(meta, spec)
        if not path.is_file():
            raise LoadError(f"File not found: {path}")
        facts = inspect_file(path, spec)

        if not force and is_current_load(meta, spec, facts.sha256):
            log_finish(meta, batch_id, "skipped", facts)
            log.info("%-17s skipped (sha256 %s already loaded)", spec.table, facts.sha256[:12])
            return Result(spec.table, "skipped", None, time.monotonic() - started)

        log.info("%-17s loading %s rows from %s", spec.table, f"{facts.data_rows:,}", spec.file)
        rows = load_file(spec, path, facts, batch_id)
        log_finish(meta, batch_id, "success", facts, rows)
        elapsed = time.monotonic() - started
        log.info("%-17s success: %s rows in %.1fs (batch %s)", spec.table, f"{rows:,}", elapsed, batch_id)
        return Result(spec.table, "success", rows, elapsed)

    except BaseException as exc:  # also KeyboardInterrupt: never leave a row stuck in 'running'
        message = f"{type(exc).__name__}: {exc}"[:2000]
        log_finish(meta, batch_id, "failed", facts, None, message)
        if not isinstance(exc, Exception):
            raise
        if isinstance(exc, LoadError):
            log.error("%-17s failed: %s", spec.table, exc)
        else:
            log.exception("%-17s failed with an unexpected error", spec.table)
        return Result(spec.table, "failed", None, time.monotonic() - started)


def setup_logging(run_id: uuid.UUID) -> Path:
    config.LOG_DIR.mkdir(exist_ok=True)
    logfile = config.LOG_DIR / f"load_bronze_{datetime.now():%Y%m%d_%H%M%S}_{str(run_id)[:8]}.log"
    fmt = logging.Formatter("%(asctime)s %(levelname)-7s %(message)s", "%Y-%m-%d %H:%M:%S")
    root = logging.getLogger()
    root.setLevel(logging.INFO)
    for handler in (logging.StreamHandler(sys.stdout), logging.FileHandler(logfile, encoding="utf-8")):
        handler.setFormatter(fmt)
        root.addHandler(handler)
    return logfile


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description="Load raw CSV files into the Bronze schema.")
    parser.add_argument("--tables", nargs="+", metavar="TABLE", help="only these bronze tables (default: all)")
    parser.add_argument("--force", action="store_true", help="reload even if the same file was already loaded")
    parser.add_argument("--dry-run", action="store_true", help="validate files and report; write nothing")
    args = parser.parse_args(argv)

    config.check_env()
    specs = read_manifest(config.MANIFEST_PATH)
    if args.tables:
        unknown = set(args.tables) - {s.table for s in specs}
        if unknown:
            parser.error(f"unknown table(s): {', '.join(sorted(unknown))}")
        specs = [s for s in specs if s.table in args.tables]

    run_id = uuid.uuid4()
    logfile = setup_logging(run_id)
    version = loader_version()
    log.info("Run %s | loader %s | source %s%s", run_id, version, config.RAW_DATA_DIR,
             " | DRY RUN (no writes)" if args.dry_run else "")

    with psycopg.connect(autocommit=True) as meta:
        results = [process(meta, s, run_id, version, args.force, args.dry_run) for s in specs]

    log.info("Summary:")
    for r in results:
        log.info("  %-17s %-10s %12s  %7.1fs", r.table, r.status,
                 f"{r.rows:,}" if r.rows is not None else "-", r.seconds)
    failed = [r.table for r in results if r.status == "failed"]
    log.info("Finished: %d ok, %d failed. Log file: %s", len(results) - len(failed), len(failed), logfile)
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
