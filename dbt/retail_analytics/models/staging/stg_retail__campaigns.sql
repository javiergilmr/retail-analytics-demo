-- Grain: campaign. The campaign window is inclusive of both days (BR-11).
with source as (

    select * from {{ source('bronze', 'campaign_desc') }}

),

typed as (

    select
        campaign::smallint      as campaign_id,
        description             as campaign_type,
        start_day::smallint     as start_day_number,
        end_day::smallint       as end_day_number,
        _batch_id,
        _source_row_number
    from source

)

select
    campaign_id,
    campaign_type,
    start_day_number,
    end_day_number,
    (end_day_number - start_day_number + 1)::smallint as duration_days,
    _batch_id,
    _source_row_number
from typed
