-- =============================================================================
-- Retail Analytics Platform — Data quality audit (Phase 6)
-- 02_dq_results.sql : persisted dbt test results (docs/data-quality-design.md 4.3)
-- Idempotent: safe to re-run. Requires schema ops (sql/bronze/00_schemas.sql).
--
-- Written by the dbt on-run-end macro macros/dq/log_dq_results.sql after every
-- dbt build / dbt test. dbt writes to these tables but does not own them (DQ7).
-- =============================================================================

CREATE TABLE IF NOT EXISTS ops.dq_run (
    invocation_id   uuid        PRIMARY KEY,
    command         text        NOT NULL,
    target_name     text        NOT NULL,
    started_at      timestamptz NOT NULL,
    finished_at     timestamptz NOT NULL,
    tests_total     integer     NOT NULL,
    tests_passed    integer     NOT NULL,
    tests_warned    integer     NOT NULL,
    tests_failed    integer     NOT NULL,
    tests_errored   integer     NOT NULL,
    tests_skipped   integer     NOT NULL,
    CONSTRAINT dq_run_time_order_ck CHECK (finished_at >= started_at),
    CONSTRAINT dq_run_totals_ck CHECK (
        tests_total = tests_passed + tests_warned + tests_failed + tests_errored + tests_skipped
    )
);

COMMENT ON TABLE ops.dq_run IS
    'One row per dbt invocation that executed tests (data tests and unit tests).';

CREATE TABLE IF NOT EXISTS ops.dq_test_result (
    invocation_id       uuid          NOT NULL REFERENCES ops.dq_run (invocation_id) ON DELETE CASCADE,
    test_unique_id      text          NOT NULL,
    test_name           text          NOT NULL,
    test_type           text          NOT NULL,
    dq_dimension        text          NOT NULL,
    layer               text          NOT NULL,
    model_name          text,
    column_name         text,
    severity            text          NOT NULL,
    status              text          NOT NULL,
    failures            bigint,
    execution_seconds   numeric(10,3),
    message             text,
    PRIMARY KEY (invocation_id, test_unique_id),
    CONSTRAINT dq_test_result_status_ck CHECK (status IN ('pass', 'warn', 'fail', 'error', 'skipped')),
    CONSTRAINT dq_test_result_severity_ck CHECK (severity IN ('error', 'warn')),
    CONSTRAINT dq_test_result_dimension_ck CHECK (dq_dimension IN (
        'Completeness', 'Uniqueness', 'Validity', 'Integrity', 'Consistency',
        'Reconciliation', 'Known anomalies', 'Logic', 'Unclassified'
    )),
    CONSTRAINT dq_test_result_layer_ck CHECK (layer IN ('bronze', 'silver', 'intermediate', 'gold', 'dq', 'unknown'))
);

COMMENT ON TABLE ops.dq_test_result IS
    'One row per test per dbt invocation: status, failing-row count and classification (layer, dimension).';

CREATE INDEX IF NOT EXISTS dq_test_result_test_ix
    ON ops.dq_test_result (test_unique_id, invocation_id);
