-- Sales line fact (BR-01): one row per basket x product.
-- Discounts are positive amounts (G3); KPI formulas verified in silver-design 8.1 (V3).
-- Promotion attributes come from the matching product-store-week (G4, V2).
{{
    config(
        indexes=[
            {'columns': ['basket_id', 'product_id'], 'unique': True},
            {'columns': ['household_id']},
            {'columns': ['product_id']},
            {'columns': ['day_number']},
        ]
    )
}}

with lines as (
    select * from {{ ref('stg_retail__transactions') }}
),

products as (
    select product_id, is_fuel from {{ ref('stg_retail__products') }}
),

covered as (
    select * from {{ ref('int_promotion_store_weeks') }}
),

promotions as (
    select product_id, store_id, week_number, display_codes, mailer_codes, is_on_display, is_in_mailer
    from {{ ref('stg_retail__promotions') }}
),

labels as (
    select * from {{ ref('int_promotion_code_labels') }}
)

select
    l.basket_id,
    l.product_id,
    l.household_id,
    l.store_id,
    l.day_number,
    l.transaction_time,
    l.quantity,
    case when p.is_fuel then 0 else l.quantity end                  as unit_quantity,
    l.sales_value,
    -l.retail_disc                                                  as loyalty_discount_amount,
    -l.coupon_disc                                                  as coupon_discount_amount,
    -l.coupon_match_disc                                            as coupon_match_discount_amount,
    l.sales_value + l.coupon_disc                                   as customer_paid_amount,
    l.sales_value - l.retail_disc - l.coupon_match_disc             as gross_shelf_value,
    p.is_fuel,
    l.is_zero_quantity,
    l.is_zero_sales,
    l.has_positive_retail_disc,
    l.sales_value + l.coupon_disc < 0                               as is_coupon_exceeds_value,
    c.store_id is not null                                          as is_promo_covered,
    coalesce(pr.is_on_display, false)                               as is_on_display,
    coalesce(pr.display_codes ~ '[1-9]', false)                     as is_on_display_excl_in_shelf,
    coalesce(pr.is_in_mailer, false)                                as is_in_mailer,
    dl.label_list                                                   as display_locations,
    ml.label_list                                                   as mailer_locations
from lines as l
join products as p using (product_id)
left join covered as c
       on c.store_id = l.store_id and c.week_number = l.week_number
left join promotions as pr
       on pr.product_id = l.product_id and pr.store_id = l.store_id and pr.week_number = l.week_number
left join labels as dl
       on dl.code_type = 'display' and dl.code_list = pr.display_codes
left join labels as ml
       on ml.code_type = 'mailer' and ml.code_list = pr.mailer_codes
