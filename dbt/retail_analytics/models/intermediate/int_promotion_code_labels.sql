-- Human-readable labels for every possible display / mailer code list in stg_retail__promotions (V2).
-- A key holds at most two codes (source_row_count <= 2), so single codes and ordered pairs cover every list.
-- Pairs use the same text ordering as string_agg(... order by code) in Silver.
-- tests/assert_every_promotion_code_list_has_label.sql proves full coverage.
with display as (
    select display_code as code, display_location as label from {{ ref('display_locations') }}
),

mailer as (
    select mailer_code as code, mailer_location as label from {{ ref('mailer_locations') }}
)

select 'display' as code_type, code::text as code_list, label as label_list from display
union all
select 'display', a.code || ',' || b.code, a.label || ' | ' || b.label
from display as a join display as b on a.code < b.code
union all
select 'mailer', code::text, label from mailer
union all
select 'mailer', a.code || ',' || b.code, a.label || ' | ' || b.label
from mailer as a join mailer as b on a.code < b.code
