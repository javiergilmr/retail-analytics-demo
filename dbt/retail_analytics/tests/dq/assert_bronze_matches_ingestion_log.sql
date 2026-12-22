-- N1 (GAP-2): each Bronze table holds exactly the rows of its current successful load in ops.ingestion_log,
-- and every row carries that load's batch id. Detects changes made to Bronze after the load.
{{ config(tags=['dq_reconciliation'], store_failures=true, schema='dq') }}
{%- set tables = ['transaction_data', 'causal_data', 'product', 'hh_demographic',
                  'campaign_desc', 'campaign_table', 'coupon', 'coupon_redempt'] %}

with bronze as (
    {%- for t in tables %}
    select 'bronze.{{ t }}' as target_table,
           count(*) as bronze_rows,
           count(distinct _batch_id) as batch_count,
           min(_batch_id::text) as batch_id
    from {{ source('bronze', t) }}
    {%- if not loop.last %}
    union all{% endif %}
    {%- endfor %}
),

current_load as (
    select target_table, batch_id::text as batch_id, rows_loaded
    from {{ source('ops', 'v_bronze_current_load') }}
)

select
    b.target_table,
    b.bronze_rows,
    l.rows_loaded,
    b.batch_count,
    b.batch_id     as bronze_batch_id,
    l.batch_id     as logged_batch_id
from bronze as b
left join current_load as l using (target_table)
where l.target_table is null
   or b.bronze_rows <> l.rows_loaded
   or b.batch_count <> 1
   or b.batch_id <> l.batch_id
