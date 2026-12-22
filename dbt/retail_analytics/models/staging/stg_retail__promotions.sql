-- Grain: product x store x week, made unique by aggregation (D3, R-03).
-- Some keys appear twice in the source with different codes; the codes are kept as sorted lists.
-- Display code 'A' (In-Shelf) counts as on display; see analyses/validate_display_code_a.sql.
{{
    config(
        indexes=[{'columns': ['product_id', 'store_id', 'week_number'], 'unique': True}]
    )
}}

with source as (

    select
        product_id::integer     as product_id,
        store_id::integer       as store_id,
        week_no::smallint       as week_number,
        display                 as display_code,
        mailer                  as mailer_code,
        _batch_id,
        _source_row_number
    from {{ source('bronze', 'causal_data') }}

)

select
    product_id,
    store_id,
    week_number,
    string_agg(distinct display_code, ',' order by display_code)   as display_codes,
    string_agg(distinct mailer_code, ',' order by mailer_code)     as mailer_codes,
    bool_or(display_code <> '0')                                    as is_on_display,
    bool_or(mailer_code <> '0')                                     as is_in_mailer,
    count(distinct display_code) > 1
        or count(distinct mailer_code) > 1                          as has_conflicting_codes,
    count(*)::smallint                                              as source_row_count,
    _batch_id,
    min(_source_row_number)                                         as _source_row_number
from source
group by product_id, store_id, week_number, _batch_id
