-- Whole-period purchasing behaviour per household (Q12). One row per household in the transactions.
with baskets as (

    select distinct basket_id, household_id, day_number
    from {{ ref('stg_retail__transactions') }}

),

sales as (

    select household_id, sum(sales_value) as lifetime_sales_value
    from {{ ref('stg_retail__transactions') }}
    group by household_id

)

select
    b.household_id,
    min(b.day_number)                                   as first_purchase_day,
    max(b.day_number)                                   as last_purchase_day,
    count(*)                                            as lifetime_basket_count,
    count(distinct b.day_number)                        as purchase_day_count,
    s.lifetime_sales_value,
    -- average gap between consecutive distinct purchase days; NULL with a single purchase day
    (max(b.day_number) - min(b.day_number))::numeric
        / nullif(count(distinct b.day_number) - 1, 0)   as avg_days_between_trips,
    {{ var('last_transaction_day') }} - max(b.day_number) as recency_days
from baskets as b
join sales as s using (household_id)
group by b.household_id, s.lifetime_sales_value
