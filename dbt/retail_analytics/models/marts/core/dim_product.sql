-- Product dimension (BR-08, BR-12): all products, path-based hierarchy keys.
{{ config(indexes=[{'columns': ['product_id'], 'unique': True}]) }}

with products as (
    select * from {{ ref('stg_retail__products') }}
),

sold as (
    select distinct product_id from {{ ref('stg_retail__transactions') }}
)

select
    p.product_id,
    p.manufacturer_id,
    p.department,
    p.commodity,
    p.sub_commodity,
    {{ dbt_utils.generate_surrogate_key(['p.department']) }}                                as department_key,
    {{ dbt_utils.generate_surrogate_key(['p.department', 'p.commodity']) }}                 as commodity_key,
    {{ dbt_utils.generate_surrogate_key(['p.department', 'p.commodity', 'p.sub_commodity']) }} as sub_commodity_key,
    p.brand_type,
    p.package_size,
    p.is_fuel,
    p.is_hierarchy_unknown,
    s.product_id is not null                                                                as is_sold
from products as p
left join sold as s using (product_id)
