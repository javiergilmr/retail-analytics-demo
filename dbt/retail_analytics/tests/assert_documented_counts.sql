-- Known reductions and anomalies match the counts the data generator planted
-- (seeds/expected_counts.csv). Severity error: a difference means the source changed
-- and the documentation must be reviewed.
{{ config(tags=['dq_anomaly'], store_failures=true, schema='dq', severity='error') }}
with observed as (

    select 'coupon exact duplicates removed' as check_name,
           (select count(*) from {{ source('bronze', 'coupon') }})
         - (select count(*) from {{ ref('stg_retail__coupons') }}) as actual
    union all
    select 'causal surplus rows aggregated' as check_name,
           (select count(*) from {{ source('bronze', 'causal_data') }})
         - (select count(*) from {{ ref('stg_retail__promotions') }}) as actual
    union all
    select 'positive retail discounts (R-08)' as check_name,
           (select count(*) from {{ ref('stg_retail__transactions') }} where has_positive_retail_disc) as actual
    union all
    select 'zero-quantity lines' as check_name,
           (select count(*) from {{ ref('stg_retail__transactions') }} where is_zero_quantity) as actual
    union all
    select 'zero-sales lines' as check_name,
           (select count(*) from {{ ref('stg_retail__transactions') }} where is_zero_sales) as actual
    union all
    select 'fuel products (D4)' as check_name,
           (select count(*) from {{ ref('stg_retail__products') }} where is_fuel) as actual
    union all
    select 'products with unknown department (R-09)' as check_name,
           (select count(*) from {{ ref('stg_retail__products') }} where department = 'UNKNOWN') as actual
    union all
    select 'products without package size (R-11)' as check_name,
           (select count(*) from {{ ref('stg_retail__products') }} where package_size is null) as actual

)

select o.check_name, e.expected, o.actual
from observed as o
left join {{ ref('expected_counts') }} as e using (check_name)
where e.expected is null or o.actual <> e.expected
