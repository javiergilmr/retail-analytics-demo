-- Acceptance criterion 2 (G-P6): rows, baskets and sales value match Silver exactly.
{{ config(tags=['dq_reconciliation'], store_failures=true, schema='dq') }}
with silver as (
    select count(*) as line_count, count(distinct basket_id) as basket_count, sum(sales_value) as sales_value
    from {{ ref('stg_retail__transactions') }}
),

checks as (
    select 'fct_sales_line rows' as check_name, s.line_count::numeric as expected,
           (select count(*) from {{ ref('fct_sales_line') }})::numeric as actual from silver s
    union all
    select 'fct_sales_line sales_value', s.sales_value,
           (select sum(sales_value) from {{ ref('fct_sales_line') }}) from silver s
    union all
    select 'fct_basket rows', s.basket_count,
           (select count(*) from {{ ref('fct_basket') }}) from silver s
    union all
    select 'fct_basket sales_value', s.sales_value,
           (select sum(sales_value) from {{ ref('fct_basket') }}) from silver s
    union all
    select 'fct_basket line_count', s.line_count,
           (select sum(line_count) from {{ ref('fct_basket') }}) from silver s
    union all
    select 'mart_household_week sales_value', s.sales_value,
           (select sum(sales_value) from {{ ref('mart_household_week') }}) from silver s
    union all
    select 'mart_household_week baskets', s.basket_count,
           (select sum(basket_count) from {{ ref('mart_household_week') }}) from silver s
    union all
    select 'dim_household sales_value', s.sales_value,
           (select sum(lifetime_sales_value) from {{ ref('dim_household') }}) from silver s
)

select * from checks where actual is distinct from expected
