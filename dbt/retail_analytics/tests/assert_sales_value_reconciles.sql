-- Total sales_value in Silver equals Bronze (text cast to numeric) within one cent.
-- The Bronze total carries the E-notation residues (R-01); rounding removes them.
{{ config(tags=['dq_reconciliation'], store_failures=true, schema='dq') }}
with totals as (
    select
        (select sum(sales_value::numeric) from {{ source('bronze', 'transaction_data') }}) as bronze_total,
        (select sum(sales_value) from {{ ref('stg_retail__transactions') }})           as silver_total
)
select * from totals where abs(bronze_total - silver_total) >= 0.01
