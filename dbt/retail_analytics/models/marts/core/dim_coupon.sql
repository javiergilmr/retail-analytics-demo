-- Coupon dimension (BR-10): one row per coupon_upc x campaign, with a single-column key for Power BI.
select
    {{ dbt_utils.generate_surrogate_key(['coupon_upc', 'campaign_id']) }}  as coupon_key,
    coupon_upc,
    campaign_id,
    count(*)                                                                as valid_product_count
from {{ ref('stg_retail__coupons') }}
group by coupon_upc, campaign_id
