-- Basket fact: one row per shopping trip. Sums the additive measures of fct_sales_line.
-- Each basket has a single household, store, day and time (tested in Silver).
{{ config(indexes=[{'columns': ['basket_id'], 'unique': True}, {'columns': ['household_id']}]) }}

select
    basket_id,
    household_id,
    store_id,
    day_number,
    transaction_time,
    count(*)                                    as line_count,
    sum(unit_quantity)                          as unit_quantity,
    sum(sales_value)                            as sales_value,
    sum(loyalty_discount_amount)                as loyalty_discount_amount,
    sum(coupon_discount_amount)                 as coupon_discount_amount,
    sum(coupon_match_discount_amount)           as coupon_match_discount_amount,
    sum(customer_paid_amount)                   as customer_paid_amount,
    sum(gross_shelf_value)                      as gross_shelf_value,
    bool_or(coupon_discount_amount > 0)         as has_coupon_discount,
    bool_or(is_fuel)                            as includes_fuel
from {{ ref('fct_sales_line') }}
group by basket_id, household_id, store_id, day_number, transaction_time
