-- Grain: coupon_upc x campaign x product. Exact duplicate rows are collapsed (BR-10);
-- source_row_count keeps how many Bronze rows each Silver row represents.
-- coupon_upc is an identifier (S6); its 11-digit format is tested on the source, because an explicit
-- cast to varchar(11) would truncate silently.
with source as (

    select * from {{ source('bronze', 'coupon') }}

)

select
    coupon_upc::varchar(11)         as coupon_upc,
    campaign::smallint              as campaign_id,
    product_id::integer             as product_id,
    count(*)::smallint              as source_row_count,
    _batch_id,
    min(_source_row_number)         as _source_row_number
from source
group by 1, 2, 3, _batch_id
