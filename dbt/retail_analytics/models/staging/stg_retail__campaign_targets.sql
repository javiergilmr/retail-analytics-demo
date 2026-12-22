-- Grain: household x campaign. The source description duplicates campaigns.campaign_type and is dropped;
-- tests/assert_campaign_target_type_matches_campaign.sql proves they always agree.
with source as (

    select * from {{ source('bronze', 'campaign_table') }}

)

select
    household_key::integer  as household_id,
    campaign::smallint      as campaign_id,
    _batch_id,
    _source_row_number
from source
