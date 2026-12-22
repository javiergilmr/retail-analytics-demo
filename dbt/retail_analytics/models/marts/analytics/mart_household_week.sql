-- Household x week, dense from each household's first purchase week to the last transaction week (G6).
-- Weeks without purchases are rows with zeros, so averages per household-week are correct (Q2, Q12).
{{ config(indexes=[{'columns': ['household_id', 'week_number'], 'unique': True}]) }}

with dates as (
    select day_number, week_number from {{ ref('dim_date') }}
),

baskets as (
    select b.*, d.week_number
    from {{ ref('fct_basket') }} as b
    join dates as d using (day_number)
),

first_week as (
    select household_id, min(week_number) as first_week_number
    from baskets
    group by household_id
),

spine as (
    select f.household_id, w.week_number::smallint as week_number
    from first_week as f
    cross join lateral generate_series(
        f.first_week_number::int,
        ({{ var('last_transaction_day') }} + 1) / 7 + 1
    ) as w(week_number)
),

weekly as (
    select
        household_id,
        week_number,
        count(*)                    as basket_count,
        sum(sales_value)            as sales_value,
        sum(customer_paid_amount)   as customer_paid_amount,
        sum(unit_quantity)::bigint  as unit_quantity
    from baskets
    group by household_id, week_number
),

week_bounds as (
    select week_number, min(day_number) as week_start_day, max(day_number) as week_end_day
    from dates
    group by week_number
),

active_campaigns as (
    select s.household_id, s.week_number, count(*) as active_campaign_count
    from spine as s
    join week_bounds as wb using (week_number)
    join {{ ref('stg_retail__campaign_targets') }} as t on t.household_id = s.household_id
    join {{ ref('stg_retail__campaigns') }} as c on c.campaign_id = t.campaign_id
    where c.start_day_number <= wb.week_end_day
      and c.end_day_number   >= wb.week_start_day
    group by s.household_id, s.week_number
)

select
    s.household_id,
    s.week_number,
    coalesce(w.basket_count, 0)             as basket_count,
    coalesce(w.sales_value, 0)              as sales_value,
    coalesce(w.customer_paid_amount, 0)     as customer_paid_amount,
    coalesce(w.unit_quantity, 0)            as unit_quantity,
    w.household_id is not null              as is_purchase_week,
    coalesce(a.active_campaign_count, 0)    as active_campaign_count
from spine as s
left join weekly as w using (household_id, week_number)
left join active_campaigns as a using (household_id, week_number)
