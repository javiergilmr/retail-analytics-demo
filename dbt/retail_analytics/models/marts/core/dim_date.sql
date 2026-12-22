-- Synthetic calendar (BR-05, BR-06, D1, G8): days 1-719 (F2). No month or weekday names (G-P5).
with days as (

    select generate_series(1, {{ var('max_calendar_day') }})::smallint as day_number

)

select
    day_number,
    (date '{{ var("synthetic_anchor_date") }}' + (day_number - 1))::date    as synthetic_date,
    ((day_number + 1) / 7 + 1)::smallint                                    as week_number,
    greatest(1, ((day_number + 1) / 7) * 7 - 1)::smallint                   as week_start_day_number,
    (((day_number + 1) / 7 + 1) * 7 - 2)::smallint                          as week_end_day_number,
    ((day_number + 1) % 7 + 1)::smallint                                    as week_day_index,
    day_number <= {{ var('last_transaction_day') }}                         as is_transaction_period,
    case
        when day_number <  {{ var('trend_period_1_start_day') }} then 'Ramp-up'
        when day_number <= {{ var('trend_period_1_end_day') }}   then 'Period 1'
        when day_number <= {{ var('trend_period_2_end_day') }}   then 'Period 2'
        else 'After transaction period'
    end                                                                     as trend_period
from days
