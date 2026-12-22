-- Grain: household x day x coupon x campaign.
with source as (

    select * from {{ source('bronze', 'coupon_redempt') }}

)

select
    household_key::integer      as household_id,
    day::smallint               as day_number,
    coupon_upc::varchar(11)     as coupon_upc,
    campaign::smallint          as campaign_id,
    _batch_id,
    _source_row_number
from source
