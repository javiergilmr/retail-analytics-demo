-- dim_date covers days 1..max_calendar_day with no gaps, and synthetic dates are consecutive.
{{ config(tags=['dq_completeness'], store_failures=true, schema='dq') }}
select count(*) as days, min(day_number) as first_day, max(day_number) as last_day,
       max(synthetic_date) - min(synthetic_date) + 1 as date_span
from {{ ref('dim_date') }}
having count(*) <> {{ var('max_calendar_day') }}
    or min(day_number) <> 1
    or max(day_number) <> {{ var('max_calendar_day') }}
    or max(synthetic_date) - min(synthetic_date) + 1 <> {{ var('max_calendar_day') }}
