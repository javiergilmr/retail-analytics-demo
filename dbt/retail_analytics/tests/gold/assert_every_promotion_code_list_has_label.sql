-- Every display / mailer code list observed in the promotions has a label (V2).
{{ config(tags=['dq_completeness'], store_failures=true, schema='dq') }}
with lists as (
    select distinct 'display' as code_type, display_codes as code_list from {{ ref('stg_retail__promotions') }}
    union
    select distinct 'mailer', mailer_codes from {{ ref('stg_retail__promotions') }}
)

select l.*
from lists as l
left join {{ ref('int_promotion_code_labels') }} as k using (code_type, code_list)
where k.code_list is null
