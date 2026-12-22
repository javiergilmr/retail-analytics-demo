-- silver-design 5.2: unit of quantity for fuel products (results in silver-design 8.2).
-- Fuel lines follow two patterns: a metered volume (quantity > 1) and a fixed amount (quantity = 1).
-- For the volume pattern, value per 1,000 units is shown: if quantity were thousandths of a gallon,
-- this would be the price per gallon.
select
    case when t.quantity > 1 then 'volume (quantity > 1)'
         when t.quantity = 1 then 'fixed amount (quantity = 1)'
         else 'zero quantity' end                                      as pattern,
    count(*)                                                            as lines,
    count(distinct t.product_id)                                        as products,
    sum(t.sales_value)                                                  as sales_value,
    min(t.quantity)                                                     as min_quantity,
    percentile_cont(0.5) within group (order by t.quantity)             as median_quantity,
    max(t.quantity)                                                     as max_quantity,
    percentile_cont(0.5) within group (order by t.sales_value)          as median_sales_value,
    percentile_cont(0.5) within group (
        order by t.sales_value * 1000.0 / nullif(t.quantity, 0)
    )                                                                   as median_value_per_1000_units,
    corr(t.quantity, t.sales_value)                                     as corr_quantity_sales
from {{ ref('stg_retail__transactions') }} as t
join {{ ref('stg_retail__products') }} as p using (product_id)
where p.is_fuel
group by 1
order by lines desc
