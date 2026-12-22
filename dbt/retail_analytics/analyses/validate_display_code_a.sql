-- silver-design 5.3: should display code 'A' (In-Shelf) count as "on display" for Q13?
-- Shows how many promoted product-store-weeks depend on code 'A' alone.
select
    count(*)                                                                as promoted_keys,
    count(*) filter (where display_codes = 'A')                             as display_a_only,
    count(*) filter (where display_codes = 'A' and not is_in_mailer)        as display_a_only_no_mailer,
    round(100.0 * count(*) filter (where display_codes = 'A' and not is_in_mailer)
          / count(*), 2)                                                    as pct_promotion_only_from_a
from {{ ref('stg_retail__promotions') }}
