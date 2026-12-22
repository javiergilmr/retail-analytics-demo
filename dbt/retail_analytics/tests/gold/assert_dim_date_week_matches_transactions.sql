-- BR-05: the calendar's week_number equals the source week of every transaction.
{{ config(tags=['dq_consistency'], store_failures=true, schema='dq') }}
select t.basket_id, t.product_id, t.day_number, t.week_number, d.week_number as calendar_week
from {{ ref('stg_retail__transactions') }} as t
join {{ ref('dim_date') }} as d using (day_number)
where d.week_number <> t.week_number
