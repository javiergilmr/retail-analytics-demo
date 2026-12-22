-- Coupon redemption fact: one row per household x day x coupon x campaign.
select
    household_id,
    day_number,
    {{ dbt_utils.generate_surrogate_key(['coupon_upc', 'campaign_id']) }}  as coupon_key,
    campaign_id
from {{ ref('stg_retail__coupon_redemptions') }}
