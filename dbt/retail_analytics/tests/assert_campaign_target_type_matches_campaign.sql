-- The description dropped from campaign_table always matches the campaign's type.
{{ config(tags=['dq_consistency'], store_failures=true, schema='dq') }}
select t.household_key, t.campaign, t.description, c.campaign_type
from {{ source('bronze', 'campaign_table') }} as t
join {{ ref('stg_retail__campaigns') }} as c
  on c.campaign_id = t.campaign::smallint
where t.description <> c.campaign_type
