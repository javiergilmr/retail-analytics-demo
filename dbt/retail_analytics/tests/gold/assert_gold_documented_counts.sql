-- Gold counts planted by the data generator (seeds/expected_counts.csv; see docs/gold-design.md).
-- Severity error: a difference means the data or a rule changed and the documentation must be reviewed.
{{ config(tags=['dq_anomaly'], store_failures=true, schema='dq', severity='error') }}
with observed as (
    select 'trend: Growing' as check_name,
           (select count(*) from {{ ref('dim_household') }} where spend_trend_segment = 'Growing') as actual
    union all
    select 'trend: Stable' as check_name,
           (select count(*) from {{ ref('dim_household') }} where spend_trend_segment = 'Stable') as actual
    union all
    select 'trend: Declining' as check_name,
           (select count(*) from {{ ref('dim_household') }} where spend_trend_segment = 'Declining') as actual
    union all
    select 'trend: Lapsed' as check_name,
           (select count(*) from {{ ref('dim_household') }} where spend_trend_segment = 'Lapsed') as actual
    union all
    select 'trend: Not classifiable' as check_name,
           (select count(*) from {{ ref('dim_household') }} where spend_trend_segment = 'Not classifiable') as actual
    union all
    select 'households with demographics' as check_name,
           (select count(*) from {{ ref('dim_household') }} where has_demographics) as actual
    union all
    select 'households ever targeted' as check_name,
           (select count(*) from {{ ref('dim_household') }} where is_ever_targeted) as actual
    union all
    select 'products never sold (BR-12)' as check_name,
           (select count(*) from {{ ref('dim_product') }} where not is_sold) as actual
    union all
    select 'stores with promotion data' as check_name,
           (select count(*) from {{ ref('dim_store') }} where has_promotion_data) as actual
    union all
    select 'coupons (coupon_upc x campaign)' as check_name,
           (select count(*) from {{ ref('dim_coupon') }}) as actual
    union all
    select 'truncated campaign windows' as check_name,
           (select count(*) from {{ ref('dim_campaign') }} where is_window_truncated) as actual
    union all
    select 'lines where coupon exceeds value (V1)' as check_name,
           (select count(*) from {{ ref('fct_sales_line') }} where is_coupon_exceeds_value) as actual
    union all
    select 'lines in promotion-covered store-weeks' as check_name,
           (select count(*) from {{ ref('fct_sales_line') }} where is_promo_covered) as actual
    union all
    select 'lines matching a promotion' as check_name,
           (select count(*) from {{ ref('fct_sales_line') }} where is_on_display or is_in_mailer) as actual
    union all
    select 'household-weeks (dense)' as check_name,
           (select count(*) from {{ ref('mart_household_week') }}) as actual
    union all
    select 'household-weeks with purchases' as check_name,
           (select count(*) from {{ ref('mart_household_week') }} where is_purchase_week) as actual
)

select o.check_name, e.expected, o.actual
from observed as o
left join {{ ref('expected_counts') }} as e using (check_name)
where e.expected is null or o.actual <> e.expected
