-- Campaign lift (Q9, D5, G5): weekly difference-in-differences per campaign.
-- Spend and baskets per household per week = window total / (households x window_days / 7).
-- DiD = (targeted campaign - targeted baseline) - (control campaign - control baseline).
-- Rates are rounded to the contract scale (4 dp) first, so the DiD is exact on the stored components.
-- Observational association, not a causal effect (requirements section 8).
with windows as (
    select * from {{ ref('int_campaign_windows') }}
),

groups as (
    select * from {{ ref('int_campaign_lift_groups') }}
),

group_sizes as (
    select campaign_id, lift_group, count(*) as households
    from groups
    group by campaign_id, lift_group
),

activity as (
    select
        g.campaign_id,
        g.lift_group,
        coalesce(sum(b.sales_value) filter (where b.day_number <= w.baseline_end_day), 0)   as baseline_sales,
        coalesce(sum(b.sales_value) filter (where b.day_number >= w.campaign_start_day), 0) as campaign_sales,
        count(b.basket_id) filter (where b.day_number <= w.baseline_end_day)                as baseline_baskets,
        count(b.basket_id) filter (where b.day_number >= w.campaign_start_day)              as campaign_baskets
    from groups as g
    join windows as w using (campaign_id)
    left join {{ ref('fct_basket') }} as b
           on b.household_id = g.household_id
          and b.day_number between w.baseline_start_day and w.campaign_end_day
    group by g.campaign_id, g.lift_group
),

rates as (
    select
        a.campaign_id,
        a.lift_group,
        n.households,
        round(a.baseline_sales   / (n.households * w.window_days / 7.0), 4)  as baseline_spend_per_hh_week,
        round(a.campaign_sales   / (n.households * w.window_days / 7.0), 4)  as campaign_spend_per_hh_week,
        round(a.baseline_baskets / (n.households * w.window_days / 7.0), 4)  as baseline_baskets_per_hh_week,
        round(a.campaign_baskets / (n.households * w.window_days / 7.0), 4)  as campaign_baskets_per_hh_week
    from activity as a
    join group_sizes as n using (campaign_id, lift_group)
    join windows as w using (campaign_id)
),

pivoted as (
    select
        w.campaign_id,
        w.campaign_type,
        w.campaign_start_day,
        w.campaign_end_day,
        w.baseline_start_day,
        w.baseline_end_day,
        w.window_days,
        t.households                        as targeted_households,
        c.households                        as control_households,
        t.baseline_spend_per_hh_week        as targeted_baseline_spend_per_hh_week,
        t.campaign_spend_per_hh_week        as targeted_campaign_spend_per_hh_week,
        c.baseline_spend_per_hh_week        as control_baseline_spend_per_hh_week,
        c.campaign_spend_per_hh_week        as control_campaign_spend_per_hh_week,
        t.baseline_baskets_per_hh_week      as targeted_baseline_baskets_per_hh_week,
        t.campaign_baskets_per_hh_week      as targeted_campaign_baskets_per_hh_week,
        c.baseline_baskets_per_hh_week      as control_baseline_baskets_per_hh_week,
        c.campaign_baskets_per_hh_week      as control_campaign_baskets_per_hh_week
    from windows as w
    join rates as t on t.campaign_id = w.campaign_id and t.lift_group = 'targeted'
    join rates as c on c.campaign_id = w.campaign_id and c.lift_group = 'control'
)

select
    *,
    (targeted_campaign_spend_per_hh_week - targeted_baseline_spend_per_hh_week)
      - (control_campaign_spend_per_hh_week - control_baseline_spend_per_hh_week)       as spend_lift_did,
    round(((targeted_campaign_spend_per_hh_week - targeted_baseline_spend_per_hh_week)
      - (control_campaign_spend_per_hh_week - control_baseline_spend_per_hh_week))
      / nullif(targeted_baseline_spend_per_hh_week, 0), 6)                              as spend_lift_did_pct,
    (targeted_campaign_baskets_per_hh_week - targeted_baseline_baskets_per_hh_week)
      - (control_campaign_baskets_per_hh_week - control_baseline_baskets_per_hh_week)   as basket_lift_did
from pivoted
