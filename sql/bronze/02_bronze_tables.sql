-- =============================================================================
-- Retail Analytics Platform — Bronze layer
-- 02_bronze_tables.sql : raw tables, one per source CSV
-- Idempotent: safe to re-run (CREATE TABLE IF NOT EXISTS).
--
-- Design (see ingestion/README.md):
--   * Every source column is stored as TEXT, exactly as received. Casting,
--     trimming, deduplication and renaming happen in Silver (dbt staging).
--     Rationale: SALES_VALUE / RETAIL_DISC contain scientific-notation values
--     (R-01) and blanks are encoded as ' ' (R-09/R-11); a typed load would fail
--     or silently alter data before it is preserved.
--   * Column names = source header, lower-cased, same order as in the file.
--   * No primary keys or unique constraints on business columns: the source
--     has known duplicates (coupon R-04, causal_data R-03) that Bronze must keep.
--   * Lineage columns (prefixed "_") on every row:
--       _batch_id           -> ops.ingestion_log.batch_id (not an enforced FK,
--                              to avoid per-row checks on 36.8 M rows)
--       _source_file        file name the row came from
--       _source_row_number  1-based data row number in the file (header excluded)
--       _loaded_at          load timestamp
--   * Loads are full-refresh per table inside one transaction
--     (TRUNCATE + INSERT), so re-runs never duplicate rows.
-- =============================================================================

-- ---------------------------------------------------------------------------
-- transaction_data.csv — 2,595,732 rows — grain: basket x product
-- ---------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS bronze.transaction_data (
    household_key       text,
    basket_id           text,
    day                 text,
    product_id          text,
    quantity            text,
    sales_value         text,
    store_id            text,
    retail_disc         text,
    trans_time          text,
    week_no             text,
    coupon_disc         text,
    coupon_match_disc   text,
    _batch_id           uuid        NOT NULL,
    _source_file        text        NOT NULL,
    _source_row_number  bigint      NOT NULL,
    _loaded_at          timestamptz NOT NULL DEFAULT now()
);
COMMENT ON TABLE bronze.transaction_data IS
    'Raw transaction_data.csv: one row per basket x product. All business columns as text.';

-- ---------------------------------------------------------------------------
-- causal_data.csv — 36,786,524 rows — grain: product x store x week (NOT unique, R-03)
-- ---------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS bronze.causal_data (
    product_id          text,
    store_id            text,
    week_no             text,
    display             text,
    mailer              text,
    _batch_id           uuid        NOT NULL,
    _source_file        text        NOT NULL,
    _source_row_number  bigint      NOT NULL,
    _loaded_at          timestamptz NOT NULL DEFAULT now()
);
COMMENT ON TABLE bronze.causal_data IS
    'Raw causal_data.csv: in-store display / mailer promotions by product x store x week. '
    'Documented grain is not unique in the source (15,245 surplus rows).';

-- ---------------------------------------------------------------------------
-- product.csv — 92,353 rows — grain: product
-- ---------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS bronze.product (
    product_id            text,
    manufacturer          text,
    department            text,
    brand                 text,
    commodity_desc        text,
    sub_commodity_desc    text,
    curr_size_of_product  text,
    _batch_id             uuid        NOT NULL,
    _source_file          text        NOT NULL,
    _source_row_number    bigint      NOT NULL,
    _loaded_at            timestamptz NOT NULL DEFAULT now()
);
COMMENT ON TABLE bronze.product IS
    'Raw product.csv: product master with department > commodity > sub-commodity hierarchy.';

-- ---------------------------------------------------------------------------
-- hh_demographic.csv — 801 rows — grain: household (CRLF line endings, R-14)
-- Column order kept as in the file: classification_5 precedes classification_4.
-- ---------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS bronze.hh_demographic (
    classification_1    text,
    classification_2    text,
    classification_3    text,
    homeowner_desc      text,
    classification_5    text,
    classification_4    text,
    kid_category_desc   text,
    household_key       text,
    _batch_id           uuid        NOT NULL,
    _source_file        text        NOT NULL,
    _source_row_number  bigint      NOT NULL,
    _loaded_at          timestamptz NOT NULL DEFAULT now()
);
COMMENT ON TABLE bronze.hh_demographic IS
    'Raw hh_demographic.csv: anonymised demographics for 801 of 2,500 households.';

-- ---------------------------------------------------------------------------
-- campaign_desc.csv — 30 rows — grain: campaign
-- ---------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS bronze.campaign_desc (
    description         text,
    campaign            text,
    start_day           text,
    end_day             text,
    _batch_id           uuid        NOT NULL,
    _source_file        text        NOT NULL,
    _source_row_number  bigint      NOT NULL,
    _loaded_at          timestamptz NOT NULL DEFAULT now()
);
COMMENT ON TABLE bronze.campaign_desc IS
    'Raw campaign_desc.csv: campaign type and active day range.';

-- ---------------------------------------------------------------------------
-- campaign_table.csv — 7,208 rows — grain: household x campaign
-- ---------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS bronze.campaign_table (
    description         text,
    household_key       text,
    campaign            text,
    _batch_id           uuid        NOT NULL,
    _source_file        text        NOT NULL,
    _source_row_number  bigint      NOT NULL,
    _loaded_at          timestamptz NOT NULL DEFAULT now()
);
COMMENT ON TABLE bronze.campaign_table IS
    'Raw campaign_table.csv: campaigns received by each household.';

-- ---------------------------------------------------------------------------
-- coupon.csv — 124,548 rows — grain: coupon x product x campaign (5,164 exact duplicates, R-04)
-- ---------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS bronze.coupon (
    coupon_upc          text,
    product_id          text,
    campaign            text,
    _batch_id           uuid        NOT NULL,
    _source_file        text        NOT NULL,
    _source_row_number  bigint      NOT NULL,
    _loaded_at          timestamptz NOT NULL DEFAULT now()
);
COMMENT ON TABLE bronze.coupon IS
    'Raw coupon.csv: products each coupon is redeemable for, per campaign. Contains exact duplicate rows.';

-- ---------------------------------------------------------------------------
-- coupon_redempt.csv — 2,318 rows — grain: household x day x coupon x campaign
-- ---------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS bronze.coupon_redempt (
    household_key       text,
    day                 text,
    coupon_upc          text,
    campaign            text,
    _batch_id           uuid        NOT NULL,
    _source_file        text        NOT NULL,
    _source_row_number  bigint      NOT NULL,
    _loaded_at          timestamptz NOT NULL DEFAULT now()
);
COMMENT ON TABLE bronze.coupon_redempt IS
    'Raw coupon_redempt.csv: coupon redemptions by household and day.';
