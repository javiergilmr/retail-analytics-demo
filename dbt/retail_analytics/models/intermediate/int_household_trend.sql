-- Household spend trend (Q2, Q5): D2 as amended by G1 (docs/gold-design.md section 10).
-- Period 1 = days 120-415, period 2 = days 416-711 (equal length, after the panel ramp-up).
-- More than +band is Growing, less than -band is Declining, otherwise Stable.
-- No spend in period 2 is Lapsed; no spend in period 1 is Not classifiable.
with periods as (

    select
        household_id,
        coalesce(sum(sales_value) filter (
            where day_number between {{ var('trend_period_1_start_day') }} and {{ var('trend_period_1_end_day') }}
        ), 0) as period_1_sales,
        coalesce(sum(sales_value) filter (
            where day_number between {{ var('trend_period_1_end_day') }} + 1 and {{ var('trend_period_2_end_day') }}
        ), 0) as period_2_sales
    from {{ ref('stg_retail__transactions') }}
    group by household_id

),

classified as (

    select
        household_id,
        period_1_sales,
        period_2_sales,
        case when period_1_sales > 0
             then (period_2_sales - period_1_sales) / period_1_sales end      as change_pct
    from periods

)

select
    household_id,
    period_1_sales,
    period_2_sales,
    change_pct,
    case
        when period_1_sales <= 0                         then 'Not classifiable'
        when period_2_sales <= 0                         then 'Lapsed'
        when change_pct >  {{ var('trend_stable_band') }} then 'Growing'
        when change_pct < -{{ var('trend_stable_band') }} then 'Declining'
        else 'Stable'
    end as spend_trend_segment
from classified
