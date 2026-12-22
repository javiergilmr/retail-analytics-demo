-- Grain: household (only some households have demographics). Business names only where the meaning is certain (R-15).
-- *_rank columns give the ordinal sort the text values lack (e.g. Level10 < Level2).
with source as (

    select * from {{ source('bronze', 'hh_demographic') }}

)

select
    household_key::integer                                          as household_id,
    classification_1                                                as age_group,
    case classification_1
        when '18-24' then 1 when '25-34' then 2 when '35-44' then 3
        when '45-54' then 4 when '55-64' then 5 when '65+'   then 6
    end::smallint                                                   as age_group_rank,
    classification_2,
    classification_3,
    regexp_replace(classification_3, '\D', '', 'g')::smallint       as classification_3_rank,
    classification_4,
    regexp_replace(classification_4, '\D', '', 'g')::smallint       as classification_4_rank,
    classification_5,
    regexp_replace(classification_5, '\D', '', 'g')::smallint       as classification_5_rank,
    homeowner_desc,
    kid_category_desc                                               as kid_category,
    case
        when kid_category_desc = 'None/Unknown' then null
        else regexp_replace(kid_category_desc, '\D', '', 'g')::smallint
    end                                                             as kid_category_rank,
    _batch_id,
    _source_row_number
from source
