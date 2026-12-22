-- Composite referential integrity for redemptions:
--   (coupon_upc, campaign_id)   must exist in coupons
--   (household_id, campaign_id) must exist in campaign targets
{{ config(tags=['dq_integrity'], store_failures=true, schema='dq') }}
select r.household_id, r.day_number, r.coupon_upc, r.campaign_id, 'missing coupon' as issue
from {{ ref('stg_retail__coupon_redemptions') }} as r
where not exists (
    select 1 from {{ ref('stg_retail__coupons') }} as c
    where c.coupon_upc = r.coupon_upc and c.campaign_id = r.campaign_id
)
union all
select r.household_id, r.day_number, r.coupon_upc, r.campaign_id, 'missing campaign target' as issue
from {{ ref('stg_retail__coupon_redemptions') }} as r
where not exists (
    select 1 from {{ ref('stg_retail__campaign_targets') }} as t
    where t.household_id = r.household_id and t.campaign_id = r.campaign_id
)
