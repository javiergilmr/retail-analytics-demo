-- Campaign targeting fact (BR-11): one row per household x campaign.
-- Coupon Redemption Rate = AVERAGE(has_redeemed). Every redemption belongs to a targeted household.
with redemptions as (
    select household_id, campaign_id, count(*) as redemption_count
    from {{ ref('stg_retail__coupon_redemptions') }}
    group by household_id, campaign_id
)

select
    t.household_id,
    t.campaign_id,
    coalesce(r.redemption_count, 0)     as redemption_count,
    r.household_id is not null          as has_redeemed
from {{ ref('stg_retail__campaign_targets') }} as t
left join redemptions as r using (household_id, campaign_id)
