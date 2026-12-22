-- Grain: product. Blank and placeholder hierarchy values are mapped to 'UNKNOWN' (R-09, R-10).
-- Department labels are not remapped (R-13). Fuel flag per D4 / BR-02.
{{
    config(
        indexes=[{'columns': ['product_id'], 'unique': True}]
    )
}}

with source as (

    select * from {{ source('bronze', 'product') }}

),

cleaned as (

    select
        product_id::integer                                 as product_id,
        manufacturer::integer                               as manufacturer_id,
        coalesce(nullif(trim(department), ''), 'UNKNOWN')   as department,
        case
            when nullif(trim(commodity_desc), '') is null
              or trim(commodity_desc) = 'NO COMMODITY DESCRIPTION' then 'UNKNOWN'
            else trim(commodity_desc)
        end                                                 as commodity,
        case
            when nullif(trim(sub_commodity_desc), '') is null
              or trim(sub_commodity_desc) = 'NO SUBCOMMODITY DESCRIPTION' then 'UNKNOWN'
            else trim(sub_commodity_desc)
        end                                                 as sub_commodity,
        trim(brand)                                         as brand_type,
        nullif(trim(curr_size_of_product), '')              as package_size,
        _batch_id,
        _source_row_number
    from source

)

select
    product_id,
    manufacturer_id,
    department,
    commodity,
    sub_commodity,
    brand_type,
    package_size,
    sub_commodity = '{{ var("fuel_sub_commodity") }}'       as is_fuel,
    'UNKNOWN' in (department, commodity, sub_commodity)    as is_hierarchy_unknown,
    _batch_id,
    _source_row_number
from cleaned
