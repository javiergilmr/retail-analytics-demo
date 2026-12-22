# Ingestion — Bronze loader

Loads the raw CSV source files into the `bronze` schema of the database named by `PGDATABASE` (`retail_demo` for the
synthetic data; see the quick start in the [README](../README.md)). Set `RAW_DATA_DIR` to read the files from another
folder; the default is `data/synthetic/demo`.

| File | Purpose |
|---|---|
| `manifest.toml` | Source files: target table, file name and exact expected header |
| `config.py` | Paths and environment loading. Credentials come only from `PG*` env vars or `.env` |
| `load_bronze.py` | The loader (CLI) |

## Prerequisites

1. PostgreSQL running: `docker compose up -d`
2. Bronze DDL applied: `sql/bronze/00_schemas.sql`, `01_ops_ingestion_log.sql`, `02_bronze_tables.sql`
3. `.env` created from `.env.example`
4. Dependencies installed in the venv: `.venv\Scripts\python -m pip install -r requirements.txt`

## Usage (from the repo root)

```powershell
.venv\Scripts\python -m ingestion.load_bronze --dry-run          # validate files, write nothing
.venv\Scripts\python -m ingestion.load_bronze                    # load all files
.venv\Scripts\python -m ingestion.load_bronze --tables product   # load a subset
.venv\Scripts\python -m ingestion.load_bronze --force            # reload even if unchanged
```

Exit code: `0` if every file succeeded or was skipped, `1` if any failed. Logs go to the console and to
`logs/load_bronze_<timestamp>_<run>.log` (git-ignored).

## Guarantees

- **Source files are never modified.** They are opened read-only.
- **Re-runs are safe.**
  - A file whose SHA-256 matches the table's current load is `skipped`.
  - Otherwise the table is fully refreshed (`TRUNCATE` + `INSERT`) inside one transaction, so it can never end up
    half-loaded or duplicated.
- **Fail fast on drift.** The loader stops if a CSV header or a bronze table's columns differ from the manifest.
- **Every row stays traceable.** Bronze rows carry `_batch_id`, `_source_file`, `_source_row_number` (the line in
  the file) and `_loaded_at`. Every attempt is recorded in `ops.ingestion_log`, including skipped and failed ones.
- **Row counts must reconcile.** If the rows in the file, the rows copied and the rows inserted differ, the
  transaction is rolled back.

## Useful queries

```sql
SELECT * FROM ops.v_bronze_current_load;                           -- what is in Bronze now
SELECT * FROM ops.ingestion_log ORDER BY started_at DESC LIMIT 20;  -- recent attempts
```
