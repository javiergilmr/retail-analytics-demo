-- =============================================================================
-- Retail Analytics Platform — Bronze layer
-- 00_schemas.sql : schemas for raw data and ingestion metadata
-- Target database: retail_analytics (PostgreSQL 17)
-- Idempotent: safe to re-run.
-- =============================================================================

CREATE SCHEMA IF NOT EXISTS bronze;
COMMENT ON SCHEMA bronze IS
    'Raw layer. Lossless copy of the source CSV files: every source column stored as text, '
    'plus lineage columns. No cleaning, typing or deduplication happens here (see Silver / dbt staging).';

CREATE SCHEMA IF NOT EXISTS ops;
COMMENT ON SCHEMA ops IS
    'Operational metadata: ingestion audit log and load status.';
