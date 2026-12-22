-- P5: nothing is lost silently. Every Bronze row is represented in Silver:
-- row counts are equal, and for the two aggregated models sum(source_row_count) equals the Bronze count.
{{ config(tags=['dq_reconciliation'], store_failures=true, schema='dq') }}
with counts as (

    select 'transactions' as model,
           (select count(*) from {{ source('bronze', 'transaction_data') }}) as bronze_rows,
           (select count(*) from {{ ref('stg_retail__transactions') }}) as silver_rows
    union all
    select 'products',
           (select count(*) from {{ source('bronze', 'product') }}),
           (select count(*) from {{ ref('stg_retail__products') }})
    union all
    select 'household_demographics',
           (select count(*) from {{ source('bronze', 'hh_demographic') }}),
           (select count(*) from {{ ref('stg_retail__household_demographics') }})
    union all
    select 'campaigns',
           (select count(*) from {{ source('bronze', 'campaign_desc') }}),
           (select count(*) from {{ ref('stg_retail__campaigns') }})
    union all
    select 'campaign_targets',
           (select count(*) from {{ source('bronze', 'campaign_table') }}),
           (select count(*) from {{ ref('stg_retail__campaign_targets') }})
    union all
    select 'coupon_redemptions',
           (select count(*) from {{ source('bronze', 'coupon_redempt') }}),
           (select count(*) from {{ ref('stg_retail__coupon_redemptions') }})
    union all
    select 'coupons (sum of source_row_count)',
           (select count(*) from {{ source('bronze', 'coupon') }}),
           (select sum(source_row_count) from {{ ref('stg_retail__coupons') }})
    union all
    select 'promotions (sum of source_row_count)',
           (select count(*) from {{ source('bronze', 'causal_data') }}),
           (select sum(source_row_count) from {{ ref('stg_retail__promotions') }})

)

select * from counts where bronze_rows <> silver_rows
