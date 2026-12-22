-- Promotion fact (D3, G4): one row per product x store x week.
-- A view over Silver: available for SQL analysis, not imported into Power BI.
{{ config(materialized='view') }}

with labels as (
    select * from {{ ref('int_promotion_code_labels') }}
)

select
    p.product_id,
    p.store_id,
    p.week_number,
    p.display_codes,
    p.mailer_codes,
    dl.label_list                       as display_locations,
    ml.label_list                       as mailer_locations,
    p.is_on_display,
    p.display_codes ~ '[1-9]'           as is_on_display_excl_in_shelf,
    p.is_in_mailer,
    p.has_conflicting_codes
from {{ ref('stg_retail__promotions') }} as p
left join labels as dl on dl.code_type = 'display' and dl.code_list = p.display_codes
left join labels as ml on ml.code_type = 'mailer' and ml.code_list = p.mailer_codes
