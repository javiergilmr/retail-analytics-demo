-- =============================================================================
-- Retail Analytics Platform — Security (Phase 7, decision PB2)
-- 01_powerbi_reader.sql : read-only role used by Power BI
-- Idempotent: safe to re-run. Run it as retail_admin, the role that dbt uses:
-- the default privileges below only cover objects created by the role running it.
--
-- The role reads schemas gold and dq only. This file holds no password:
-- scripts/create_powerbi_reader.py sets it from POWERBI_PASSWORD in .env.
-- =============================================================================

DO $$
BEGIN
    IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'powerbi_reader') THEN
        CREATE ROLE powerbi_reader LOGIN
            NOSUPERUSER NOCREATEDB NOCREATEROLE NOREPLICATION NOBYPASSRLS;
    END IF;
END
$$;

COMMENT ON ROLE powerbi_reader IS 'Read-only access to gold and dq for Power BI.';

-- Second safety net: sessions start read-only (the missing write grants are the first).
ALTER ROLE powerbi_reader SET default_transaction_read_only = on;

GRANT USAGE ON SCHEMA gold, dq TO powerbi_reader;
GRANT SELECT ON ALL TABLES IN SCHEMA gold, dq TO powerbi_reader;

-- dbt drops and recreates its tables on every build: cover the future ones too.
ALTER DEFAULT PRIVILEGES IN SCHEMA gold, dq GRANT SELECT ON TABLES TO powerbi_reader;
