-- Targeted and control households per campaign (G5).
-- Targeted: households in campaign_table for the campaign (BR-11).
-- Control: households not targeted by ANY campaign whose window overlaps the baseline or campaign window.
-- One row per campaign x household; a household is never in both groups (tested by uniqueness).
with windows as (
    select * from {{ ref('int_campaign_windows') }}
),

targets as (
    select campaign_id, household_id from {{ ref('stg_retail__campaign_targets') }}
),

campaigns as (
    select campaign_id, start_day_number, end_day_number from {{ ref('stg_retail__campaigns') }}
),

households as (
    select distinct household_id from {{ ref('stg_retail__transactions') }}
)

select campaign_id, household_id, 'targeted' as lift_group
from targets

union all

select w.campaign_id, h.household_id, 'control' as lift_group
from windows as w
cross join households as h
where not exists (
    select 1
    from targets as t
    join campaigns as c using (campaign_id)
    where t.household_id = h.household_id
      and c.start_day_number <= w.campaign_end_day
      and c.end_day_number   >= w.baseline_start_day
)
