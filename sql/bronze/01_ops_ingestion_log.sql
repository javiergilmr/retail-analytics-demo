-- =============================================================================
-- Retail Analytics Platform — Bronze layer
-- 01_ops_ingestion_log.sql : audit log of every file load attempt
-- Idempotent: safe to re-run.
--
-- One row per (run, source file). A "run" is one execution of the loader and
-- may process several files; each file load is a "batch" whose batch_id is
-- stamped on every row it writes into bronze.*.
-- =============================================================================

CREATE TABLE IF NOT EXISTS ops.ingestion_log (
    batch_id         uuid        PRIMARY KEY DEFAULT gen_random_uuid(),
    run_id           uuid        NOT NULL,
    target_table     text        NOT NULL,              -- e.g. 'bronze.transaction_data'
    source_file      text        NOT NULL,              -- file name, relative to the raw data folder
    file_size_bytes  bigint,
    file_sha256      char(64),
    rows_in_file     bigint,                            -- data rows counted in the file (header excluded)
    rows_loaded      bigint,                            -- rows written to the bronze table
    status           text        NOT NULL DEFAULT 'running',
    error_message    text,
    loader_version   text,                              -- git commit / version of the loader
    started_at       timestamptz NOT NULL DEFAULT now(),
    finished_at      timestamptz,

    CONSTRAINT ingestion_log_status_chk
        CHECK (status IN ('running', 'success', 'failed', 'skipped')),
    CONSTRAINT ingestion_log_sha256_chk
        CHECK (file_sha256 IS NULL OR file_sha256 ~ '^[0-9a-f]{64}$'),
    CONSTRAINT ingestion_log_finished_chk
        CHECK ((status = 'running') = (finished_at IS NULL)),
    CONSTRAINT ingestion_log_reconciled_chk
        CHECK (status <> 'success' OR rows_loaded = rows_in_file)
);

COMMENT ON TABLE ops.ingestion_log IS
    'Audit trail of Bronze loads: one row per source file per loader run, including skipped and failed attempts.';
COMMENT ON COLUMN ops.ingestion_log.batch_id IS 'Identifier stamped as _batch_id on every bronze row written by this load.';
COMMENT ON COLUMN ops.ingestion_log.status IS
    'running | success | failed | skipped (skipped = same file_sha256 already loaded successfully).';

-- Guard against two concurrent loads into the same table.
CREATE UNIQUE INDEX IF NOT EXISTS ingestion_log_one_running_per_table_uq
    ON ops.ingestion_log (target_table)
    WHERE status = 'running';

-- Fast lookup for the idempotency check ("was this exact file already loaded?").
CREATE INDEX IF NOT EXISTS ingestion_log_success_lookup_ix
    ON ops.ingestion_log (target_table, file_sha256)
    WHERE status = 'success';

CREATE INDEX IF NOT EXISTS ingestion_log_run_ix
    ON ops.ingestion_log (run_id);

-- Latest successful load per bronze table: what is currently in Bronze.
CREATE OR REPLACE VIEW ops.v_bronze_current_load AS
SELECT DISTINCT ON (target_table)
       target_table,
       batch_id,
       source_file,
       file_sha256,
       rows_loaded,
       finished_at AS loaded_at
FROM ops.ingestion_log
WHERE status = 'success'
ORDER BY target_table, finished_at DESC;

COMMENT ON VIEW ops.v_bronze_current_load IS
    'Most recent successful load per bronze table (Bronze is full-refresh per table).';
