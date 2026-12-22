-- BR-05: week_number = floor((day_number + 1) / 7) + 1 for every transaction.
-- Integer division in PostgreSQL truncates, which equals floor for positive values.
{{ config(tags=['dq_consistency'], store_failures=true, schema='dq') }}
select basket_id, product_id, day_number, week_number
from {{ ref('stg_retail__transactions') }}
where week_number <> (day_number + 1) / 7 + 1
