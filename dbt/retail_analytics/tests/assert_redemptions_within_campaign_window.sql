-- BR-11: every redemption falls inside its campaign window (both days inclusive).
{{ config(tags=['dq_consistency'], store_failures=true, schema='dq') }}
select r.household_id, r.day_number, r.coupon_upc, r.campaign_id
from {{ ref('stg_retail__coupon_redemptions') }} as r
join {{ ref('stg_retail__campaigns') }} as c using (campaign_id)
where r.day_number not between c.start_day_number and c.end_day_number
