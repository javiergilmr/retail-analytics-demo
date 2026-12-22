# Phase 5 — Gold Layer Design

**Project:** Retail Analytics Platform
**Status:** APPROVED 2026-12-14 (decisions G1–G9). Built and tested on the synthetic data (§11).
**Date:** 2026-12-14. Figures updated to the synthetic data on 2026-12-21.
**Inputs:**
- [`business-requirements.md`](business-requirements.md): questions Q1–Q13, KPIs (§5), business rules BR-01 to BR-12,
  target grain (§7), decisions D1–D6 and V1–V3
- [`silver-design.md`](silver-design.md): the Silver models Gold reads from, and the validation results (§8)

> **[V]** marks a fact verified on the Silver tables of `retail_demo` on 2026-12-21. **[H]** marks an assumption.

---

## 1. Purpose and principles

Gold is the **dimensional model** that Power BI and analysts consume: a star schema of facts and conformed
dimensions, plus a few aggregate marts for the analyses that can't be expressed as simple measures (trend, lift).

| # | Principle |
|---|---|
| G-P1 | **Kimball star schema.** Facts hold keys and additive measures; dimensions hold descriptive attributes. Every fact key resolves to a dimension row: no orphans, no inner-join data loss (BR-07). |
| G-P2 | **Gold reads only from Silver** (`ref('stg_…')`), never from Bronze. |
| G-P3 | **One implementation per KPI** (acceptance criterion 3). dbt computes additive columns, flags and the analyses that need SQL (trend, lift). Ratios are Power BI measures on top of those columns. §7 maps every KPI. |
| G-P4 | **Business-friendly and sign-safe.** Gold column names say what a number is, e.g. `loyalty_discount_amount`. Discounts are positive amounts, as reported (BR-04). |
| G-P5 | **Synthetic time is labelled as synthetic** (BR-06). No attribute suggests a real calendar: no month or weekday names (§4.4). |
| G-P6 | **Reconciles to Silver.** Sales value, line count and basket count match Silver exactly (acceptance criterion 2). |
| G-P7 | **Contracts enforced**, as in Silver: Gold is the interface Power BI depends on. |

Power BI imports only the schema `gold`. Intermediate models are not exposed (§9, G7).

## 2. Findings that shape the design

These were verified on Silver while preparing this design (figures from the synthetic data).

| # | Finding | Impact |
|---|---|---|
| F1 | **The panel ramps up over the first ~120 days [V].** Households don't start buying on day 1. The median first purchase is day 51, and 2,416 of 2,500 households (96.6%) have made their first purchase by day 120. Days 1–90 have 2,116 active households and 739 k in sales; every later 90-day block has 2,443–2,466 households and 1.25–1.46 M. | The approved trend rule D2 (days 1–355 vs 356–711) compares an incomplete first half with a complete second half. It labels 1,394 households Growing and 794 Declining, which is partly an artefact. → **Decision G1** |
| F2 | **Campaign 30 ends on day 715, after the last transaction day (711) [V].** The campaign windows span days 230–715. | `dim_date` covers days 1–719 (project variable `max_calendar_day`). Lift windows are clipped at day 711 (G5). |
| F3 | **Campaigns overlap [V].** A household can be inside up to 4 campaign windows on the same day. 947 households were never targeted by any campaign. | The lift control group must exclude households exposed to overlapping campaigns. → **Decision G5** |
| F4 | **The promotion data covers part of the stores [V].** Only 40 of the 100 stores and 4,080 store-weeks appear in it, yet they hold 797,453 sales lines (40.5%) and 4.13 M of the 10.22 M sales value. 140,339 sales lines (0.57 M) match a promoted product-store-week. | Promotion attributes go onto the sales lines (G4), and Promo Sales Share is measured against the covered lines only. |
| F5 | **All keys resolve [V].** The 2,500 households in the transactions include every household in the targets, redemptions and demographics (0 orphans). The 100 stores in the transactions include every promotion store. 12 products were never sold (BR-12). | The dimensions are built from the full key sets. Facts need no "unknown member" rows. |

## 3. Model overview

```
                        dim_date (719)
                            │ day_number
 dim_household (2,500) ─┬── fct_sales_line (1,968,089) ──┬── dim_product (8,000)
        │               │        basket_id               └── dim_store (100)
        │               └── fct_basket (275,883)
        │
        ├── fct_campaign_target (8,938) ──── dim_campaign (30)
        ├── fct_coupon_redemption (2,535) ── dim_coupon (872) ── bridge_coupon_product (14,547) ── dim_product
        └── mart_household_week (234,838)

 mart_campaign_lift (30)              fct_promotion (2,190,895, view; not imported into Power BI)
```

Expected rows are verified counts [V].

## 4. Dimensions

### 4.1 `dim_household` ← transactions, demographics, campaign targets

**Grain:** household. **Rows:** 2,500, built from the households in the transactions.

| Column group | Columns | Rule |
|---|---|---|
| Key | `household_id` | — |
| Demographics | `age_group`, `classification_2`, `classification_3`, `classification_4`, `classification_5`, `homeowner_desc`, `kid_category`, plus the `*_rank` sort columns | Left join to Silver. Missing → `'Unknown'`, and rank NULL (BR-07) |
| | `has_demographics` | 900 true |
| Behaviour (Q12) | `first_purchase_day`, `last_purchase_day`, `lifetime_basket_count`, `lifetime_sales_value`, `avg_days_between_trips`, `recency_days` (711 − last purchase day) | Whole-period attributes, used for segmentation and slicing |
| Spend trend (Q2, Q5) | `trend_period_1_sales`, `trend_period_2_sales`, `trend_change_pct`, `spend_trend_segment`, `spend_trend_segment_sort` | Rule from **G1**. Segments: Growing / Stable / Declining / Lapsed / Not classifiable |
| Marketing (Q7) | `campaigns_targeted_count`, `is_ever_targeted` | 1,553 households targeted at least once |

### 4.2 `dim_product` ← products, transactions

**Grain:** product. **Rows:** 8,000, including the 12 never sold (BR-12).

| Columns | Rule |
|---|---|
| `product_id`, `manufacturer_id`, `department`, `commodity`, `sub_commodity`, `brand_type`, `package_size` | from Silver |
| `department_key`, `commodity_key`, `sub_commodity_key` | **Path-based keys** (BR-08): md5 of `department`, `department > commodity` and `department > commodity > sub_commodity`, through `dbt_utils.generate_surrogate_key`. The same commodity name under two departments gets two keys |
| `is_fuel`, `is_hierarchy_unknown` | from Silver |
| `is_sold` | the product appears in the transactions |

### 4.3 `dim_store` ← transactions, promotions

**Grain:** store. **Rows:** 100. The dataset has no store attributes (§3 of the requirements).

| Columns | Rule |
|---|---|
| `store_id` | — |
| `has_promotion_data` | the store appears in the promotion data (40 stores) |
| `first_sales_day`, `last_sales_day` | from the transactions |

### 4.4 `dim_date` ← generated

**Grain:** day. **Rows:** 719 (days 1–719, F2).

| Column | Rule |
|---|---|
| `day_number` | 1–719, the key used by every fact |
| `synthetic_date` | `2020-01-01 + (day_number − 1)` (D1, BR-06). It runs from 2020-01-01 to 2021-12-19. It exists so that Power BI has a contiguous date column for the date table |
| `week_number` | `floor((day_number + 1) / 7) + 1` (BR-05). Days 712–719 fall in week 103, outside the transaction period |
| `week_start_day_number`, `week_end_day_number` | for labelling weekly charts |
| `week_day_index` | position of the day in the source week, 1–7. Week 1 has only days 3–7 (it holds 5 days, BR-05) |
| `is_transaction_period` | day ≤ 711 |
| `trend_period` | `Ramp-up` / `Period 1` / `Period 2`, following **G1** |

There are deliberately **no month, quarter or weekday names**. The anchor date is arbitrary, so "January" or
"Monday" would suggest a real seasonality the data doesn't have.

> The anchor puts day 6, the first day of week 2, on a Monday (2020-01-06) **[V]**, so synthetic weeks line up with
> Monday-starting weeks in Power BI. This is a labelling convenience: the real weekday of day 1 is unknown.

### 4.5 `dim_campaign` ← campaigns, coupons

**Grain:** campaign. **Rows:** 30.

| Columns | Rule |
|---|---|
| `campaign_id`, `campaign_type`, `start_day_number`, `end_day_number`, `duration_days` | from Silver |
| `start_week_number`, `end_week_number` | BR-05 formula |
| `analysis_end_day_number`, `is_window_truncated` | `least(end_day_number, 711)`. Only campaign 30 is truncated (F2) |
| `coupon_count` | distinct coupons in the campaign |

### 4.6 `dim_coupon` and `bridge_coupon_product` ← coupons

- **`dim_coupon`.** Grain: coupon_upc × campaign (BR-10). Rows: 872. Columns:
  - `coupon_key`: md5 of `coupon_upc` and `campaign_id`, so that Power BI gets a single-column relationship;
  - `coupon_upc`, `campaign_id`;
  - `valid_product_count`.
- **`bridge_coupon_product`.** Grain: coupon × product. Rows: 14,547. Columns: `coupon_key`, `product_id`. It
  links coupons to the products they are valid for, which Q10 needs.

## 5. Facts

### 5.1 `fct_sales_line` ← transactions, products, promotions

**Grain:** basket × product (BR-01). **Rows:** 1,968,089.

| Column | Rule |
|---|---|
| `basket_id`, `product_id`, `household_id`, `store_id`, `day_number` | keys. `basket_id` is a degenerate key that groups the lines of `fct_basket` |
| `transaction_time` | from Silver |
| `quantity` | source quantity, kept for traceability |
| `unit_quantity` | `quantity`, or 0 for fuel (BR-02, D4) |
| `sales_value` | as in Silver |
| `loyalty_discount_amount` | `−retail_disc`. Positive, except the 12 documented anomalies (R-08) |
| `coupon_discount_amount` | `−coupon_disc` |
| `coupon_match_discount_amount` | `−coupon_match_disc` |
| `customer_paid_amount` | `sales_value + coupon_disc` (V3) |
| `gross_shelf_value` | `sales_value − retail_disc − coupon_match_disc` (V3) |
| `is_fuel`, `is_zero_quantity`, `is_zero_sales`, `has_positive_retail_disc` | flags (BR-02, BR-03) |
| `is_coupon_exceeds_value` | `customer_paid_amount < 0`: 2,500 lines (V1) |
| `is_promo_covered` | the line's store-week appears in the promotion data: 797,453 lines (F4) |
| `is_on_display`, `is_on_display_excl_in_shelf`, `is_in_mailer` | from the matching promotion. False when there is no match. `_excl_in_shelf` ignores code `A` (V2) |
| `display_locations`, `mailer_locations` | descriptions from the seeds, e.g. `End of aisle at the back`. NULL without a promotion (V2) |

**Materialization:** `table`, with indexes on `household_id`, `product_id` and `day_number`.

### 5.2 `fct_basket` ← `fct_sales_line`

**Grain:** basket. **Rows:** 275,883.

The columns are `basket_id`, `household_id`, `store_id`, `day_number`, `transaction_time` and `line_count`. The
additive measures of the sales line are summed: `unit_quantity`, `sales_value`, the three discount amounts,
`customer_paid_amount` and `gross_shelf_value`. Two flags complete it: `has_coupon_discount` and
`includes_fuel`.

`fct_basket` serves the basket KPIs (Q1, Q12) directly, without a distinct count over 2 M lines.

### 5.3 `fct_campaign_target` ← campaign targets, redemptions

**Grain:** household × campaign (BR-11). **Rows:** 8,938.

The columns are `household_id`, `campaign_id`, `redemption_count` and `has_redeemed`. Every redemption belongs to a
targeted household: there are 0 orphans [V]. The Coupon Redemption Rate is then the average of `has_redeemed`.

### 5.4 `fct_coupon_redemption` ← redemptions

**Grain:** household × day × coupon × campaign. **Rows:** 2,535. Columns: `household_id`, `day_number`,
`coupon_key`, `campaign_id`.

### 5.5 `fct_promotion` ← promotions (G4)

**Grain:** product × store × week (D3). **Rows:** 2,190,895. It is a **view** over Silver.

The columns are the Silver ones plus `display_locations`, `mailer_locations` and `is_on_display_excl_in_shelf`.
It serves SQL analysis of promotion coverage. Power BI doesn't import it: the sales lines already carry the
promotion attributes.

## 6. Aggregate marts

### 6.1 `mart_household_week`

**Grain:** household × week, **dense** from the household's first purchase week to week 102 (G6). **Rows:**
234,838. 153,964 of these household-weeks have purchases [V].

The columns are `household_id`, `week_number`, `sales_value`, `customer_paid_amount`, `basket_count` and
`unit_quantity`, plus:
- `is_purchase_week`;
- `active_campaign_count`: campaigns targeting the household whose window overlaps the week.

Weeks without purchases are rows with zeros, so averages per household-week are correct. It feeds the weekly
household trends (Q2) and visit frequency (Q12) in Power BI.

### 6.2 `mart_campaign_lift` (Q9, D5)

**Grain:** campaign. **Rows:** 30.

Method, for each campaign (decisions D5 and G5):
- **Campaign window:** `[start_day, least(end_day, 711)]`.
- **Baseline window:** the same number of days immediately before the start. All baselines start on day 188 or
  later, after the ramp-up (F1).
- **Targeted group:** the households in `campaign_table` for the campaign.
- **Control group:** households not targeted by **any** campaign whose window overlaps the baseline or campaign
  window. This group has 1,058–1,415 households per campaign [V].
- **Metric:** spend and baskets per household per week, i.e. the window total ÷ (households × days / 7).

| Columns |
|---|
| `campaign_id`, `campaign_type`, `targeted_households`, `control_households` |
| `targeted_baseline_spend_per_hh_week`, `targeted_campaign_spend_per_hh_week`, `control_baseline_spend_per_hh_week`, `control_campaign_spend_per_hh_week` |
| `spend_lift_did` = (targeted campaign − targeted baseline) − (control campaign − control baseline) |
| `spend_lift_did_pct` = `spend_lift_did` ÷ targeted baseline |
| the same set for baskets (visits): `…_baskets_per_hh_week`, `basket_lift_did` |

Rates are rounded to 4 decimals (the contract scale) before the DiD is computed, so the stored DiD is exact on
the stored components (found by unit test U7, data-quality-design §8).

The result is an **association**, not a causal effect (requirements §8). Targeting is not random. The dashboard must
say so.

## 7. KPI implementation map

| KPI (requirements §5) | Implementation | Source columns |
|---|---|---|
| Sales Value | Power BI measure `SUM` | `fct_sales_line.sales_value` |
| Customer Paid Amount | measure `SUM` | `customer_paid_amount` |
| Loyalty Discount / Coupon Discount | measures `SUM` | the discount amount columns. Coupon Discount = coupon + coupon match |
| Discount Rate | measure: (loyalty + coupon + match) ÷ `SUM(gross_shelf_value)` | `fct_sales_line` |
| Baskets | measure `COUNTROWS`; under a product filter, `DISTINCTCOUNT(basket_id)` on `fct_sales_line` (PB4) | `fct_basket`, `fct_sales_line` |
| Average Basket Value | measure: Sales Value ÷ Baskets | `fct_basket` |
| Units per Basket | measure: `SUM(unit_quantity)` ÷ Baskets | fuel is already 0 in `unit_quantity` |
| Active Households | measure `DISTINCTCOUNT`, on `fct_sales_line` under a product filter (PB4) | `fct_basket.household_id` |
| Spend per Household, Visit Frequency | measures over the above | — |
| Household Spend Trend | **dbt**, rule G1 | `dim_household.spend_trend_segment` |
| Category Share, Private Label Share | measures with filter context | `dim_product` |
| Campaign Reach | measures: `DISTINCTCOUNT(household_id)` (households) and `COUNTROWS` (contacts) (PB4) | `fct_campaign_target` |
| Coupon Redemption Rate | measure: rows with `has_redeemed` ÷ rows (PB4) | `fct_campaign_target` |
| Campaign Spend Lift | **dbt**; summaries across campaigns are weighted by targeted households (PB4) | `mart_campaign_lift` |
| Promo Sales Share | measure: sales with `is_on_display` or `is_in_mailer` ÷ sales with `is_promo_covered` | `fct_sales_line` |

The DAX measures are written in Phase 7. Their definitions here are binding. The entries marked PB4 were amended on
2026-12-16 ([`powerbi-design.md`](powerbi-design.md) §2); the business definitions did not change.

## 8. Tests

| Type | Examples |
|---|---|
| **Keys** | `unique` + `not_null` on every dimension key and fact grain (composite via `dbt_utils.unique_combination_of_columns`) |
| **Relationships** | every fact foreign key → its dimension: household, product, store, day, campaign, coupon. The bridge → `dim_coupon` and `dim_product` |
| **Reconciliation** | `fct_sales_line` vs Silver: rows and Σ `sales_value` equal. `fct_basket`: Σ `sales_value` = Σ over the lines; 275,883 baskets. `mart_household_week`: Σ `sales_value` equals the total |
| **Derived columns** | `customer_paid_amount = sales_value − coupon_discount_amount`. `unit_quantity = 0` for fuel. `dim_date.week_number` matches the transactions (BR-05). `dim_date` is contiguous 1–719 |
| **Domains** | `spend_trend_segment` and `trend_period` accepted values. `has_demographics` true for 900 households (error) |
| **Lift** | `control_households > 0`, and the targeted and control groups don't overlap. The DiD equals the formula from its four components |

## 9. Proposed dbt layout

```
dbt/retail_analytics/models/
├── staging/                      (Silver, exists)
├── intermediate/                 schema "intermediate", views (G7)
│   ├── int_household_trend.sql
│   ├── int_household_behaviour.sql
│   ├── int_promotion_store_weeks.sql
│   └── int_campaign_windows.sql
└── marts/                        schema "gold"
    ├── _gold__models.yml         docs, tests, contracts
    ├── core/   dim_date, dim_household, dim_product, dim_store, dim_campaign, dim_coupon,
    │           bridge_coupon_product, fct_sales_line, fct_basket, fct_campaign_target,
    │           fct_coupon_redemption, fct_promotion
    └── analytics/   mart_household_week, mart_campaign_lift
```

The new project vars for G1 are `trend_period_1_start_day: 120`, `trend_period_1_end_day: 415` and
`trend_period_2_end_day: 711`. They replace `trend_split_day`.

## 10. Decisions for the project owner

| # | Decision | Options | Recommendation |
|---|---|---|---|
| **G1** | **Revise D2 (spend trend) for the ramp-up (F1).** D2 is approved, so changing it needs your approval | (a) keep D2: days 1–355 vs 356–711; (b) common window: **days 120–415 vs 416–711**, two equal 296-day periods once 96.6% of households are active | **(b).** Under (a), 1,394 households are Growing and 794 Declining, partly because of the ramp-up. Under (b), 1,204 Growing, 303 Stable, 920 Declining, 43 Lapsed (no spend in period 2) and 30 Not classifiable (no spend in period 1) [V]. The ±10% band is kept. Requirements §5 and D2 would be amended |
| G2 | Keys | (a) natural keys: the source IDs and `day_number`; (b) surrogate integer keys everywhere | **(a).** The source IDs are stable integers, the dataset is static and there is no SCD history. Hashed keys are used only where a key is composite or path-based (`coupon_key`, hierarchy keys) |
| G3 | Discount sign in Gold | (a) positive `*_amount` columns; (b) keep the source negative values | **(a)**, as reported (BR-04). It avoids sign mistakes in DAX. Silver keeps the source sign |
| G4 | `fct_promotion` (2.2 M rows in the demo; the design is meant to scale to tens of millions) | (a) a Gold view over Silver, not imported into Power BI, with promotion attributes on the sales lines; (b) a full table, imported | **(a).** It avoids duplicating the largest table and a heavy Power BI import. Q13 and the Promo Sales Share work from `fct_sales_line` |
| G5 | Campaign-lift design (D5) | Control: (a) households not targeted by any overlapping campaign; (b) households not targeted by this campaign; (c) never-targeted households only. Baseline: the same length immediately before the start | **(a)** with that baseline. (b) is contaminated by overlapping campaigns (F3). (c) is smaller (947) and fixed across campaigns |
| G6 | `mart_household_week` density | (a) dense from each household's first purchase week; (b) only weeks with purchases | **(a).** Weekly averages need the zero weeks. Starting at the first purchase avoids counting pre-panel weeks as zero spend |
| G7 | Intermediate models | (a) views in a separate schema `intermediate`; (b) ephemeral (inlined CTEs); (c) in `gold` | **(a).** They can be inspected and debugged, and they stay out of the Power BI schema |
| G8 | `dim_date` attributes | (a) synthetic date + source weeks, **no month or weekday names**; (b) full calendar attributes | **(a)**, so no attribute suggests a real calendar (G-P5) |
| G9 | Contracts on Gold models | yes / no | **Yes**, as in Silver (S3) |

All nine recommendations were approved by the project owner on 2026-12-14. G1 amends D2 in the requirements.

## 11. Build results

Full `dbt build` on `retail_demo` (2026-12-21): **266 / 266 PASS**, 0 warnings, 0 errors, including the Gold layer: 13
tables, 7 views (6 intermediate and `fct_promotion`) and their tests. `fct_sales_line` takes 11.7 s, the slowest Gold
model. Every row count matches §3 **[V]**. The documented-count test (`assert_gold_documented_counts`, severity
`error`) compares the trend segments, promotion coverage and V1 counts with the seed `expected_counts`, and it passes.

`mart_campaign_lift` **[V]**, weighted by targeted households:

| Campaign type | Campaigns | Avg targeted / control households | Spend DiD per hh-week | As % of baseline | Campaigns with positive DiD |
|---|---:|---:|---:|---:|---:|
| TypeA | 6 | 1,036 / 1,227 | +3.12 | +5.9% | 6 |
| TypeB | 16 | 114 / 1,276 | −0.28 | −0.4% | 8 |
| TypeC | 8 | 112 / 1,165 | +1.85 | +2.7% | 6 |

Three campaigns have fewer than 50 targeted households (the smallest has 35); the report shows them but doesn't
interpret them individually.

Because the data is synthetic, the planted effects are known, and the table above can be graded. The method finds the
strong campaigns (TypeA) but underestimates them, and it cannot judge the weak ones: TypeB gets the wrong sign and
TypeC, which has no planted effect, gets a positive lift. The comparison, the probable causes (overlapping campaigns, and
a comparison in dollars between households that spend very different amounts) and the decision to keep the method are in
[`synthetic-data-design.md`](synthetic-data-design.md) §9.4.

The coupon redemption rate across all targeted household-campaigns is 14.6% [V].
