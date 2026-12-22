-- N7 (GAP-5): temporal completeness. Every day of the transaction period has at least one basket,
-- and every week 1-102 has sales.
{{ config(tags=['dq_completeness'], store_failures=true, schema='dq') }}

with days as (
    select d.day_number, d.week_number, count(b.basket_id) as baskets
    from {{ ref('dim_date') }} as d
    left join {{ ref('fct_basket') }} as b using (day_number)
    where d.is_transaction_period
    group by d.day_number, d.week_number
),

weeks as (
    select week_number, sum(baskets) as baskets
    from days
    group by week_number
)

select 'day' as grain, day_number as period, baskets from days where baskets = 0
union all
select 'week', week_number, baskets from weeks where baskets = 0
