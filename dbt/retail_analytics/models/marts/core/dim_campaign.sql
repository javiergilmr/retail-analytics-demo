-- Campaign dimension (30 rows). Windows after the last transaction day are clipped for analysis (F2).
with campaigns as (
    select * from {{ ref('stg_retail__campaigns') }}
),

coupons as (
    select campaign_id, count(distinct coupon_upc) as coupon_count
    from {{ ref('stg_retail__coupons') }}
    group by campaign_id
)

select
    c.campaign_id,
    c.campaign_type,
    c.start_day_number,
    c.end_day_number,
    c.duration_days,
    (c.start_day_number + 1) / 7 + 1                                    as start_week_number,
    (c.end_day_number + 1) / 7 + 1                                      as end_week_number,
    least(c.end_day_number, {{ var('last_transaction_day') }})          as analysis_end_day_number,
    c.end_day_number > {{ var('last_transaction_day') }}                as is_window_truncated,
    coalesce(k.coupon_count, 0)                                         as coupon_count
from campaigns as c
left join coupons as k using (campaign_id)
