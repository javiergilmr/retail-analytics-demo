-- Store dimension: 582 stores, ID only (no store attributes exist in the source).
with stores as (
    select store_id, min(day_number) as first_sales_day, max(day_number) as last_sales_day
    from {{ ref('stg_retail__transactions') }}
    group by store_id
),

promo_stores as (
    select distinct store_id from {{ ref('int_promotion_store_weeks') }}
)

select
    s.store_id,
    p.store_id is not null      as has_promotion_data,
    s.first_sales_day,
    s.last_sales_day
from stores as s
left join promo_stores as p using (store_id)
