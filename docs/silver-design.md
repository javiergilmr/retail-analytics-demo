# Phase 4 — Silver Layer Design

**Project:** Retail Analytics Platform
**Status:** COMPLETE. Design approved (S1–S6), built and validated on the synthetic retailer (§8); decisions V1–V3
approved (§9). Rewritten on 2026-12-21 with the figures of the synthetic database `retail_demo`.
**Inputs:**
- [`business-requirements.md`](business-requirements.md): business rules BR-01 to BR-12 and decisions D1–D6
- [`synthetic-data-design.md`](synthetic-data-design.md): the source data, and the data problems it contains on purpose
  (§3.3, with the codes `R-nn` used below)

All figures in this document come from the database built by the generator (`--profile demo --seed 42`). They are
fictional.

---

## 1. Purpose and principles

Silver turns the all-text Bronze tables into **typed, standardised, deduplicated and validated** tables. The rest
of the platform can then trust these tables without re-checking the raw data.

| # | Principle |
|---|---|
| P1 | **One staging model per source table**, implemented in dbt under `models/staging/` and built into schema `silver`. |
| P2 | **The source grain is kept**, with two documented exceptions: `coupon` (exact duplicates removed, BR-10) and `causal_data` (one row per key, D3). |
| P3 | **Row-level logic only.** Silver casts types, renames, trims, maps unknowns and adds row-level flags. Joins across sources, KPIs, surrogate keys and the calendar belong to **Gold**. |
| P4 | **Strict casting, failing fast.** Values are cast directly (`::integer`, `::numeric`). A value that doesn't conform makes the build fail; it is never silently converted to NULL. |
| P5 | **Nothing is lost silently.** Anomalies are *flagged*, not deleted (BR-03). Every row removed by deduplication is counted, and a reconciliation test proves it. |
| P6 | **Lineage is kept.** Each model carries `_batch_id` and `_source_row_number` from Bronze. Aggregated models keep the first row number and a `source_row_count`. |

## 2. Naming conventions

- **Models:** `stg_retail__<entity>`, following the dbt convention `stg_<source>__<entity>`, e.g.
  `silver.stg_retail__transactions`.
- **Columns:** `snake_case`, with a consistent vocabulary across models:

| Source | Silver | Why |
|---|---|---|
| `household_key` | `household_id` | consistent `_id` suffix for identifiers |
| `BASKET_ID`, `PRODUCT_ID`, `STORE_ID` | `basket_id`, `product_id`, `store_id` | — |
| `CAMPAIGN` | `campaign_id` | — |
| `DAY` | `day_number` | `day` is an SQL keyword and is ambiguous |
| `WEEK_NO` | `week_number` | — |
| `DESCRIPTION` (campaign) | `campaign_type` | the value is a type (TypeA, TypeB, TypeC) |
| `BRAND` | `brand_type` | the value is National or Private, not a brand name |
| Booleans | `is_*` / `has_*` | — |

## 3. Model specifications

*Expected rows* are the counts the generator writes to `expected_counts.csv`, after the documented reductions.

### 3.1 `stg_retail__transactions` ← `bronze.transaction_data`

**Grain:** basket × product (BR-01). **Expected rows:** 1,968,089.

| Column | Type | Rule |
|---|---|---|
| basket_id | bigint | cast |
| product_id | integer | cast |
| household_id | integer | cast `household_key` |
| store_id | integer | cast |
| day_number | smallint | cast `day` |
| week_number | smallint | cast `week_no` |
| transaction_time | time | `make_time(hhmm / 100, hhmm % 100, 0)` from `trans_time` |
| quantity | integer | cast |
| sales_value | numeric(10,2) | `round(x::numeric, 2)`. This parses the E-notation residues and turns them into 0.00 (R-01, BR-04) |
| retail_disc, coupon_disc, coupon_match_disc | numeric(10,2) | same as `sales_value`; the source sign (negative = discount) is kept |
| is_zero_quantity | boolean | `quantity = 0` (BR-03) |
| is_zero_sales | boolean | `sales_value = 0` (BR-03) |
| has_positive_retail_disc | boolean | `retail_disc > 0` after rounding: the 12 genuine cases (R-08) |

The fuel flag is **not** here: it depends on the product (P3). It is added in Gold by joining
`stg_retail__products.is_fuel`.

**Materialization:** `table`, with indexes on `(basket_id, product_id)` (unique), `household_id`, `product_id`
and `day_number`.

### 3.2 `stg_retail__products` ← `bronze.product`

**Grain:** product. **Expected rows:** 8,000.

| Column | Type | Rule |
|---|---|---|
| product_id | integer | cast |
| manufacturer_id | integer | cast `manufacturer` |
| department | text | trim; blank → `'UNKNOWN'` (R-09: 10 products) |
| commodity | text | trim; blank or a placeholder text → `'UNKNOWN'` (R-10) |
| sub_commodity | text | trim; blank or a placeholder text → `'UNKNOWN'` |
| brand_type | text | `National` / `Private` |
| package_size | text | trim `curr_size_of_product`; blank → NULL (R-11: 1,600 products). Kept as free text |
| is_fuel | boolean | `sub_commodity = 'Gasoline'` (BR-02, D4: 6 products; the name is the `fuel_sub_commodity` variable) |
| is_hierarchy_unknown | boolean | any hierarchy level is `'UNKNOWN'` |

Department labels are **not** remapped; they stay as in the source. Path-based hierarchy keys (BR-08) are built in
Gold `dim_product`.

**Materialization:** `table`, with a unique index on `product_id`.

### 3.3 `stg_retail__household_demographics` ← `bronze.hh_demographic`

**Grain:** household. **Expected rows:** 900 (of 2,500 households).

| Column | Type | Rule |
|---|---|---|
| household_id | integer | cast |
| age_group | text | `classification_1` as is: `18-24`, `25-34`, `35-44`, `45-54`, `55-64`, `65+` |
| age_group_rank | smallint | explicit `case`, 1–6. The rank cannot be taken from the digits of the text, because `65+` would sort before `18-24` |
| classification_2 | text | `X` / `Y` / `Z`, name kept generic |
| classification_3 | text | `Level1`…`Level12` |
| classification_3_rank | smallint | number extracted (1–12): fixes the `Level10 < Level2` text sort |
| classification_4 | text | `1`…`4`, `5+` |
| classification_4_rank | smallint | 1–5 (`5+` → 5) |
| classification_5 | text | `Group1`…`Group6` |
| classification_5_rank | smallint | 1–6 |
| homeowner_desc | text | as is |
| kid_category | text | `1`, `2`, `3+`, `None/Unknown` |
| kid_category_rank | smallint | `1` → 1, `2` → 2, `3+` → 3, `None/Unknown` → NULL |

Column order is normalised (classification_4 before 5, R-15). Columns are only given a business name where the
meaning is certain: `age_group`, `homeowner_desc`, `kid_category`.

**Materialization:** `table`.

### 3.4 `stg_retail__campaigns` ← `bronze.campaign_desc`

**Grain:** campaign. **Expected rows:** 30.

| Column | Type | Rule |
|---|---|---|
| campaign_id | smallint | cast |
| campaign_type | text | `description` (TypeA / TypeB / TypeC) |
| start_day_number, end_day_number | smallint | cast |
| duration_days | smallint | `end − start + 1` (window inclusive, BR-11) |

### 3.5 `stg_retail__campaign_targets` ← `bronze.campaign_table`

**Grain:** household × campaign. **Expected rows:** 8,938.

Columns: `household_id`, `campaign_id`. The source `description` is **dropped**: it duplicates
`campaign_type`, and a test verifies they always agree (§4).

### 3.6 `stg_retail__coupons` ← `bronze.coupon`

**Grain:** coupon_upc × campaign × product. **Expected rows:** 14,547 (15,347 − 800 exact duplicates, BR-10).

| Column | Type | Rule |
|---|---|---|
| coupon_upc | varchar(11) | kept as an identifier (text), not a number. An explicit cast to `varchar(11)` truncates silently in PostgreSQL, so the 11-digit format is tested on the Bronze source first |
| campaign_id | smallint | cast |
| product_id | integer | cast |
| source_row_count | smallint | rows collapsed into this one (1 or more) |
| _source_row_number | bigint | first occurrence |

### 3.7 `stg_retail__coupon_redemptions` ← `bronze.coupon_redempt`

**Grain:** household × day × coupon × campaign. **Expected rows:** 2,535.

Columns: `household_id`, `day_number`, `coupon_upc` (varchar(11)), `campaign_id`.

### 3.8 `stg_retail__promotions` ← `bronze.causal_data`

**Grain:** product × store × week, made unique by aggregation (D3). **Expected rows:** 2,190,895
(2,192,395 − 1,500).

| Column | Type | Rule |
|---|---|---|
| product_id, store_id | integer | cast |
| week_number | smallint | cast |
| display_codes | text | sorted distinct codes, e.g. `'0,5'` |
| mailer_codes | text | sorted distinct codes |
| is_on_display | boolean | any display code ≠ `'0'` |
| is_in_mailer | boolean | any mailer code ≠ `'0'` |
| has_conflicting_codes | boolean | more than one distinct display or mailer code for the key |
| source_row_count | smallint | 1 or 2 |
| _source_row_number | bigint | first occurrence |

Code descriptions (e.g. display `5` = *End of aisle at the back*, mailer `D` = *Flyer front page - featured*) come from
two **seeds** written for this project: `seeds/display_locations.csv` and `seeds/mailer_locations.csv`.

**Materialization:** `table`, with an index on `(product_id, store_id, week_number)` (unique). This is the heaviest
model.

## 4. Tests

| Type | Applied to | Examples |
|---|---|---|
| **Keys** | every model | `unique` + `not_null` on the grain: single-column keys, and composite keys via `dbt_utils.unique_combination_of_columns` |
| **Referential integrity** | facts → masters | `relationships`: transactions, coupons, promotions → products; targets, coupons, redemptions → campaigns. Composite: redemptions → (coupon_upc, campaign_id) in coupons and (household_id, campaign_id) in targets |
| **Domains** | coded columns | `accepted_values`: brand_type, campaign_type, display and mailer codes, demographic values |
| **Ranges** | numeric columns | week 1–102; day 1–711; time valid; quantity ≥ 0; sales_value ≥ 0; coupon discounts ≤ 0 |
| **Business rules** | singular tests | BR-05: `week_number = floor((day_number + 1) / 7) + 1`. Each basket has one household, store, day and time. Redemptions fall inside the campaign window. Campaign type in targets matches campaigns |
| **Reconciliation** | Bronze vs Silver | Row counts are equal; for coupons and promotions, Σ `source_row_count` equals the Bronze count (error). The reductions themselves (−800 and −1,500) are checked against `expected_counts`. Σ sales_value Bronze (text cast) = Σ Silver within 0.01: the Bronze total carries the E-notation residues |
| **Source** | Bronze | `coupon_upc` matches `^[0-9]{11}$` in coupon and coupon_redempt; `display` and `mailer` codes are in the seed lists |

Severity: every test is `error` (it fails the build). The known anomaly checks compare the observed counts with the
seed `expected_counts` (written by the generator), e.g. 12 positive retail discounts.

## 5. Validations to perform during Silver

These hypotheses are checked with analyses (`analyses/`, not part of the build) and SQL queries. The results are
in §8:

1. **Accounting identities.** Confirm the discount sign convention and the formulas of the KPIs in the requirements §5
   (Customer Paid Amount, Gross Shelf Value), and how many lines the coupon turns negative.
2. **Fuel quantity unit.** Check the relationship between `quantity` and `sales_value` for fuel products.
3. **Display code `A` (On the shelf).** Confirm whether it should count as "on display" for Q13. It currently does.

## 6. dbt layout

```
dbt/retail_analytics/
├── models/staging/
│   ├── _bronze__sources.yml
│   ├── _retail__models.yml                   column docs, tests, contracts
│   ├── _retail__unit_tests.yml
│   ├── stg_retail__transactions.sql
│   ├── stg_retail__products.sql
│   ├── stg_retail__household_demographics.sql
│   ├── stg_retail__campaigns.sql
│   ├── stg_retail__campaign_targets.sql
│   ├── stg_retail__coupons.sql
│   ├── stg_retail__coupon_redemptions.sql
│   └── stg_retail__promotions.sql
├── seeds/  display_locations.csv, mailer_locations.csv, expected_counts.csv
├── tests/  singular business-rule and reconciliation tests
├── analyses/  validation queries (§5)
└── packages.yml  dbt_utils
```

## 7. Decisions for the project owner

| # | Decision | Recommendation |
|---|---|---|
| S1 | Materialise Silver as **tables** (not views) | **Yes.** Silver is a persisted layer, and views would recompute the promotions on every Gold query |
| S2 | Add the **dbt_utils** package (`packages.yml`, downloaded by `dbt deps` from the dbt Hub) | **Yes.** It is the standard package for composite-key and expression tests |
| S3 | Enforce **model contracts** (declared column types checked at build time) | **Yes.** They document and guarantee the Silver schema; Gold and Power BI depend on it |
| S4 | Keep the dbt naming `stg_<source>__*` in schema `silver` (vs short names like `silver.transactions`) | **Keep dbt naming.** It is the recognised convention, and portfolio reviewers expect it. The source is called `retail` since the synthetic data replaced the original dataset (SD6) |
| S5 | Strict casting that fails fast (P4) | **Yes** |
| S6 | `coupon_upc` as text (`varchar(11)`) rather than `bigint` | **Text.** It is an identifier, and nothing is calculated on it |

All six recommendations were approved by the project owner on 2026-12-14.

## 8. Build and validation results

### 8.0 Build (2026-12-21)

`dbt build` on `retail_demo`: **266 / 266 PASS**, 0 warnings, 0 errors, in 32 s for the whole project (Silver, Gold and
quality layers: 3 seeds, 21 table models, 9 views, 225 data tests, 7 unit tests). Every Silver model has exactly the
expected row count from §3, and the count tests against `expected_counts` pass, so every planted problem is found in
its exact number. `stg_retail__promotions` (8.8 s) and `stg_retail__transactions` (6.4 s) are the slowest models.

The analyses and queries below were run on Silver on 2026-12-21. **[V]** marks a verified result. **[H]** marks an
interpretation the data supports but cannot prove.

### 8.1 Discount sign and price formulas

With discounts stored as negative values, the accounting identities of the source are:

- gross shelf value = `sales_value − (retail_disc + coupon_match_disc)`
- customer paid = `sales_value + coupon_disc`

So `sales_value` is already net of the loyalty discount and the retailer's coupon match. The manufacturer coupon
(`coupon_disc`) is reimbursed to the retailer, so it is not deducted from `sales_value`. These identities are rules of
the synthetic source, written by the generator. The dashboard totals depend on them, so Silver confirms they reconcile.

| Total over all lines | Value |
|---|---:|
| sales_value | 10,220,319.84 |
| customer paid (`sales_value + coupon_disc`) | 10,185,517.53 |
| retail_disc | −818,375.74 |
| coupon_disc | −34,802.31 |
| coupon_match_disc | −2,672.00 |
| gross shelf value | 11,041,367.58 |

The customer paid and gross shelf totals are identical to the Gold totals read by Power BI **[V]**.

**Findings for Gold [V].**

1. **`coupon_match_disc` never appears without `coupon_disc`** (0 lines). A match only happens on a manufacturer
   coupon.
2. **Customer Paid Amount is negative on 2,500 lines.** On these lines the coupon is worth more than the line's
   `sales_value`. They add up to −736.89, and the lowest is −0.59. The generator plants exactly 2,500 of them
   (`lines where coupon exceeds value (V1)`). → **Decision V1** (§9).
3. **`coupon_disc` is not a proxy for campaign redemptions.** Only 2,276 of the 23,905 household-days with a coupon
   discount have a redemption in `coupon_redempt`. So `coupon_disc` also covers coupons outside the 30 campaigns.
   Campaign redemption KPIs (Q8, Q10) must use `coupon_redempt`.

### 8.2 Fuel quantity unit (`validate_fuel_quantity_unit.sql`)

Fuel lines (`is_fuel`) follow **one pattern [V]**:

| Pattern | Lines | Products | Sales value | Median quantity | Median value per 1,000 units | corr(quantity, sales) |
|---|---:|---:|---:|---:|---:|---:|
| Volume (quantity > 1) | 9,689 | 6 | 298,218.13 | 11,058 | 2.73 | 0.98 |

- **R-02 is fully explained by fuel [V].** All 9,689 lines with quantity > 1,000 are fuel products, and no other
  product exceeds 1,000.
- **Fuel is 97.5% of all units [V]:** 107,047,980 of 109,762,342. Including it would make every unit KPI
  meaningless, which confirms D4 (excluded from units). Fuel is only 2.9% of sales value.
- **Unit:** quantity is **thousandths of a gallon**, and the value per 1,000 units (2.73) is a price per gallon. This is
  by construction: the generator writes fuel that way (`catalogue.toml`). On a real source it would stay a hypothesis
  **[H]**, since a data dictionary may not state the unit. It doesn't affect any rule, because fuel units are excluded.
- There are no lines with quantity = 1 for fuel, so the fixed-amount pattern of other retailers does not appear here.

### 8.3 Display code `A` (On the shelf) (`validate_display_code_a.sql`)

| Measure | Value |
|---|---:|
| Promoted product-store-weeks | 2,190,895 |
| `is_on_display` with `A` counted | 1,424,799 |
| `is_on_display` without `A` | 1,266,908 (−157,891, −11.1%) |
| Keys whose only display code is `A` | 157,891 |
| … and not in the mailer either (would stop counting as promoted) | 109,231 (5.0% of keys) |

The source describes `causal_data` as products on an in-store display (other than regular product placement), and
`A` is one of the display locations. Counting `A` therefore follows the source's own definition. Excluding it changes
the display count by 11.1%. → **Decision V2** (§9).

## 9. Decisions arising from the validations

All three were approved by the project owner on 2026-12-14, as recommended. They still apply to the synthetic data.

| # | Decision | Options | Recommendation |
|---|---|---|---|
| V1 | Lines where the coupon exceeds the line value (Customer Paid < 0, 2,500 lines) | (a) keep the value as computed; (b) floor it at 0 | **(a) Keep.** Totals stay additive and reconcile to the source; the lines are flagged in Gold (`is_coupon_exceeds_value`) |
| V2 | Does display code `A` (On the shelf) count as "on display" for Q13? | (a) yes, as now; (b) no | **(a) Yes**, following the source's definition. Gold also exposes the display location (from the seed), and `is_on_display_excl_in_shelf`, so `A` can be filtered out in Power BI |
| V3 | Update the requirements: Customer Paid Amount and Discount Rate formulas from [H] to [V] | yes / no | **Yes.** The identities of §8.1 reconcile exactly |
