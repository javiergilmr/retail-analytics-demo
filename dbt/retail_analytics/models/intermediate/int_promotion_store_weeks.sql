-- Store-weeks covered by the promotion data (F4). Defines Promo Sales Share coverage.
select distinct store_id, week_number
from {{ ref('stg_retail__promotions') }}
