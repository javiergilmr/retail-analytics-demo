-- Grain: basket x product (BR-01). One row per Bronze row.
-- Money: round(x::numeric, 2) parses the E-notation residues and turns them into 0.00 (R-01, BR-04).
-- Discount sign is kept as in the source (negative = discount).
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

with source as (

    select * from {{ source('bronze', 'transaction_data') }}

),

typed as (

    select
        basket_id::bigint                                   as basket_id,
        product_id::integer                                 as product_id,
        household_key::integer                              as household_id,
        store_id::integer                                   as store_id,
        day::smallint                                       as day_number,
        week_no::smallint                                   as week_number,
        trans_time::smallint                                as trans_time_hhmm,
        quantity::integer                                   as quantity,
        round(sales_value::numeric, 2)::numeric(10, 2)      as sales_value,
        round(retail_disc::numeric, 2)::numeric(10, 2)      as retail_disc,
        round(coupon_disc::numeric, 2)::numeric(10, 2)      as coupon_disc,
        round(coupon_match_disc::numeric, 2)::numeric(10, 2) as coupon_match_disc,
        _batch_id,
        _source_row_number
    from source

)

select
    basket_id,
    product_id,
    household_id,
    store_id,
    day_number,
    week_number,
    -- make_time fails on an invalid clock value (strict casting, P4)
    make_time(trans_time_hhmm / 100, trans_time_hhmm % 100, 0) as transaction_time,
    quantity,
    sales_value,
    retail_disc,
    coupon_disc,
    coupon_match_disc,
    quantity = 0                                            as is_zero_quantity,
    sales_value = 0                                         as is_zero_sales,
    retail_disc > 0                                         as has_positive_retail_disc,
    _batch_id,
    _source_row_number
from typed
