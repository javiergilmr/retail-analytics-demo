-- Household dimension (BR-07): all households, optional demographics shown as 'Unknown'.
with behaviour as (
    select * from {{ ref('int_household_behaviour') }}
),

demographics as (
    select * from {{ ref('stg_retail__household_demographics') }}
),

trend as (
    select * from {{ ref('int_household_trend') }}
),

targeting as (
    select household_id, count(*) as campaigns_targeted_count
    from {{ ref('stg_retail__campaign_targets') }}
    group by household_id
)

select
    b.household_id,
    d.household_id is not null                              as has_demographics,
    coalesce(d.age_group, 'Unknown')                        as age_group,
    d.age_group_rank,
    coalesce(d.classification_2, 'Unknown')                 as classification_2,
    coalesce(d.classification_3, 'Unknown')                 as classification_3,
    d.classification_3_rank,
    coalesce(d.classification_4, 'Unknown')                 as classification_4,
    d.classification_4_rank,
    coalesce(d.classification_5, 'Unknown')                 as classification_5,
    d.classification_5_rank,
    coalesce(d.homeowner_desc, 'Unknown')                   as homeowner_desc,
    coalesce(d.kid_category, 'Unknown')                     as kid_category,
    d.kid_category_rank,
    b.first_purchase_day,
    b.last_purchase_day,
    b.lifetime_basket_count,
    b.lifetime_sales_value,
    b.avg_days_between_trips,
    b.recency_days,
    t.period_1_sales                                        as trend_period_1_sales,
    t.period_2_sales                                        as trend_period_2_sales,
    t.change_pct                                            as trend_change_pct,
    t.spend_trend_segment,
    case t.spend_trend_segment
        when 'Growing' then 1 when 'Stable' then 2 when 'Declining' then 3
        when 'Lapsed' then 4 else 5
    end                                                     as spend_trend_segment_sort,
    coalesce(g.campaigns_targeted_count, 0)                 as campaigns_targeted_count,
    g.household_id is not null                              as is_ever_targeted
from behaviour as b
left join demographics as d using (household_id)
left join trend as t using (household_id)
left join targeting as g using (household_id)
