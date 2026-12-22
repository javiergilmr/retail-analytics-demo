-- Products each coupon is valid for (Q10). One row per coupon x product.
select
    {{ dbt_utils.generate_surrogate_key(['coupon_upc', 'campaign_id']) }}  as coupon_key,
    product_id
from {{ ref('stg_retail__coupons') }}
