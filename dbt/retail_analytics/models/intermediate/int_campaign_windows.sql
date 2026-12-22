-- Campaign and baseline windows for the lift analysis (D5, G5).
-- Campaign window: [start_day, least(end_day, last transaction day)] (F2).
-- Baseline window: the same number of days immediately before the start.
with campaigns as (

    select
        campaign_id,
        campaign_type,
        start_day_number,
        end_day_number,
        least(end_day_number, {{ var('last_transaction_day') }}) as campaign_end_day
    from {{ ref('stg_retail__campaigns') }}

)

select
    campaign_id,
    campaign_type,
    start_day_number                                            as campaign_start_day,
    campaign_end_day,
    campaign_end_day - start_day_number + 1                     as window_days,
    start_day_number - (campaign_end_day - start_day_number + 1) as baseline_start_day,
    start_day_number - 1                                        as baseline_end_day
from campaigns
