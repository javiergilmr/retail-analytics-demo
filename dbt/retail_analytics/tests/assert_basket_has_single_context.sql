-- Each basket belongs to exactly one household, store, day and time.
{{ config(tags=['dq_consistency'], store_failures=true, schema='dq') }}
select basket_id
from {{ ref('stg_retail__transactions') }}
group by basket_id
having count(distinct household_id) > 1
    or count(distinct store_id) > 1
    or count(distinct day_number) > 1
    or count(distinct transaction_time) > 1
