# Phase 1 — Business Requirements

**Project:** Retail Analytics Platform
**Data:** synthetic, from a fictional retailer ([`synthetic-data-design.md`](synthetic-data-design.md))
**Status:** Approved by the project owner on 2026-12-14, including decisions D1–D6 (§11). Amended the same day with the
Silver validation results and decisions V1–V3 ([`silver-design.md`](silver-design.md) §8–§9), and with G1 from the
Gold design ([`gold-design.md`](gold-design.md) §10), which amends D2. Silver and Gold are built.
**Date:** 2026-12-14. Figures updated to the synthetic data on 2026-12-21.

> Facts marked **[V]** were verified on the data of the synthetic database `retail_demo`.
> Items marked **[D]** reference an owner decision (all resolved in §11). **[H]** marks a hypothesis to validate in Silver.

---

## 1. Business context

A grocery retailer runs a loyalty-card programme. For **2,500 frequent-shopper households** it has two years of
complete purchase history **[V]**:

- 711 days of activity, 275,883 shopping trips, 2.0 M sales lines, 8,000 products and 100 stores.
- Direct-marketing history: **30 campaigns** of three types (TypeA, B, C) and the coupons each campaign included.
- Weekly in-store and mailer promotion data for 40 of the 100 stores.

Each team analyses this data in its own way, so the definitions of *sales*, *active customer* and *campaign
effect* differ from team to team and reports don't reconcile.

## 2. Problem statement

> The commercial and marketing teams need **one trusted, consistently defined view** of customer purchasing
> behaviour, category performance and marketing effectiveness, so they can decide where to invest
> promotional budget and how to target households.

The platform must turn the raw files into a governed dimensional model and an executive dashboard that answer the
questions in §4, using the same KPI definitions everywhere (§5).

## 3. Stakeholders and decisions supported

| Persona | Main decisions | Primary questions |
|---|---|---|
| **Executive / Commercial Director** | Overall performance, where to focus | Q1, Q2, Q3 |
| **Category Manager** | Range, private-label strategy, category growth | Q4, Q5, Q6 |
| **CRM / Marketing Manager** | Campaign and coupon investment, targeting | Q7, Q8, Q9, Q10 |
| **Customer Insights Analyst** | Segmentation, retention, demographic drivers | Q2, Q11, Q12 |

Store operations is **out of scope** as a persona. The dataset has no store attributes (location, format,
size), only store IDs **[V]**.

## 4. Analytical questions (prioritised)

Priority: **M** = Must, **S** = Should, **C** = Could (MoSCoW). Several questions are the usual ones
for a retailer with a loyalty programme.

| ID | Question | Priority | Sources | Feasibility / caveat |
|---|---|:-:|---|---|
| Q1 | How do sales, baskets and average basket value evolve week by week? | M | transaction_data | Full coverage |
| Q2 | How many households are spending **more** over time and how many **less**, and who are they? | M | transaction_data, hh_demographic | Demographics for 36% of households only |
| Q3 | What share of revenue is given away through discounts (loyalty, coupon, coupon-match)? | M | transaction_data | Sign convention to validate (BR-04) |
| Q4 | Which departments and commodities drive sales and growth? | M | transaction_data, product | The hierarchy is not strictly nested (BR-08) |
| Q5 | Among growing households, which categories are growing fastest? Among declining ones, where are they disengaging? | S | transaction_data, product | Needs the household trend segment from Q2 |
| Q6 | How do private label and national brands compare in share and trend? | S | product, transaction_data | — |
| Q7 | Which households were targeted by which campaigns, and what was each campaign's reach? | M | campaign_table, campaign_desc | Full coverage |
| Q8 | What is the coupon redemption rate by campaign and campaign type? | M | coupon_redempt, campaign_table, coupon | The source doesn't say which coupons each household received. Use `coupon_redempt`, not `coupon_disc`: most coupon discounts are not campaign redemptions **[V]** (silver-design §8.1) |
| Q9 | Does direct marketing increase engagement (spend and visits of targeted vs non-targeted households, before vs during a campaign)? | M | transaction_data, campaign_table, campaign_desc | Observational, not a controlled experiment: reported as association |
| Q10 | Do coupon redeemers buy products they already bought, or try new ones? | C | coupon_redempt, coupon, transaction_data | Redemptions do not link to a basket line (BR-10) |
| Q11 | Which demographic factors are associated with higher spend or with engagement in certain categories? | S | hh_demographic, transaction_data | Anonymised attributes; 900 households |
| Q12 | How loyal are households (visit frequency, recency, days between trips)? | S | transaction_data | — |
| Q13 | How much do in-store displays and mailer features lift product sales? | C | causal_data, transaction_data | Only 40 of 100 stores; duplicated keys (BR-09). Display code `A` (On the shelf) counts as on display (V2) |

## 5. KPI definitions (draft)

All monetary values are in USD **[H]**. The data has no currency field, and the retailer is fictional and US-style.
Discount columns are **negative** numbers in the source **[V]**.

| KPI | Definition (business) | Formula (on sales lines) | Notes |
|---|---|---|---|
| **Sales Value** | Revenue received by the retailer | `SUM(sales_value)` | Headline revenue KPI. It includes the manufacturer coupon reimbursement (a rule of the source) |
| **Customer Paid Amount** | What the shopper actually paid | `SUM(sales_value + coupon_disc)` | Coupon discounts are negative, so adding them reduces the amount. **[V]** the accounting identities reconcile (silver-design §8.1). Negative on 2,500 lines where the coupon exceeds the line value: kept as computed and flagged (V1) |
| **Loyalty Discount** | Discounts from the loyalty card | `-SUM(retail_disc)` | Reported as a positive amount |
| **Coupon Discount** | Manufacturer plus retailer-matched coupons | `-SUM(coupon_disc + coupon_match_disc)` | — |
| **Discount Rate** | Share of gross value given away | `(Loyalty Discount + Coupon Discount) / SUM(sales_value − retail_disc − coupon_match_disc)` | The denominator is the gross shelf value: `sales_value` is already net of the loyalty discount and the coupon match. **[V]** the totals reconcile (silver-design §8.1) |
| **Baskets (Trips)** | Number of shopping trips | `COUNT(DISTINCT basket_id)` | — |
| **Average Basket Value** | Spend per trip | `Sales Value / Baskets` | — |
| **Units per Basket** | Items per trip | `SUM(quantity) / Baskets` | **Fuel excluded** (BR-02) |
| **Active Households** | Households with ≥ 1 trip in the period | `COUNT(DISTINCT household_key)` | — |
| **Spend per Household** | Average spend per active household | `Sales Value / Active Households` | — |
| **Visit Frequency** | Trips per active household | `Baskets / Active Households` | Per week or per period |
| **Household Spend Trend** | Growing / Stable / Declining / Lapsed / Not classifiable | Spend in days 416–711 vs days 120–415: more than +10% is Growing, less than −10% is Declining, otherwise Stable. No spend in the second period is Lapsed; no spend in the first is Not classifiable | D2, amended by G1 |
| **Category Share** | Share of sales by department or commodity | `Sales Value(category) / Sales Value` | — |
| **Private Label Share** | Share of sales from private label | `Sales Value(brand = 'Private') / Sales Value` | — |
| **Campaign Reach** | Households targeted by a campaign | `COUNT(DISTINCT household_key)` in campaign_table | — |
| **Coupon Redemption Rate** | Targeted households that redeemed ≥ 1 coupon | `Redeeming households / Targeted households` per campaign | Household-based, because coupon-level denominators are unknown for TypeA |
| **Campaign Spend Lift** | Change in spend of targeted households during a campaign vs their baseline, compared with non-targeted households | Difference-in-differences on weekly spend | D5 |
| **Promo Sales Share** | Sales of product-store-weeks on display or in the mailer | Join sales to causal_data on product, store and week | Limited coverage (Q13) |

## 6. Business rules (draft)

| ID | Rule | Basis |
|---|---|---|
| BR-01 | The atomic sales grain is **one basket × one product** line. Each basket belongs to exactly one household, store, day and time. | [V] |
| BR-02 | **Fuel** means sub-commodity `Gasoline` (6 products, department `Fuel`). It is kept in sales value but **excluded from unit-based KPIs**, because its `quantity` is thousandths of a gallon, not a unit count. | [V] R-02; the unit is by construction |
| BR-03 | Lines with `quantity = 0` and/or `sales_value = 0` are **kept and flagged**, not deleted. They count towards baskets but not towards units. | [V] R-06/R-07 |
| BR-04 | Discounts are stored as negative values; KPIs report them as positive amounts. Values within ±0.005 of 0, including the scientific-notation residues, are treated as **0.00**. | [V] R-01/R-08 |
| BR-05 | `week_no` follows the source definition (week 1 = days 1–5, then 7-day weeks). The date dimension must reproduce `week_no = floor((day + 1) / 7) + 1`. | [V] |
| BR-06 | There are no calendar dates. A **synthetic date** is derived as `2020-01-01 + (day − 1)` and labelled as synthetic in every output. | D1 |
| BR-07 | All 2,500 households are analysed. Demographic attributes are **optional** (900 households); missing ones show as `Unknown`, so households are never dropped by an inner join. | [V] R-16 |
| BR-08 | The product hierarchy is department > commodity > sub-commodity, keyed by the **full path**, because the same name can appear under different parents. Blanks and placeholder texts map to `Unknown`. | [V] R-09/R-10/R-12 |
| BR-09 | Promotion data: the documented key product × store × week has conflicting duplicates. They are aggregated to **one row per key**, with `on_display` / `in_mailer` flags and the list of codes observed. | [V] R-03, D3 |
| BR-10 | A coupon is identified by **(coupon_upc, campaign)**. Duplicate rows in `coupon` are removed. A redemption is attributed to a campaign, not to a basket line. | [V] R-04/R-05 |
| BR-11 | A household is "targeted" by a campaign only if it appears in `campaign_table` for that campaign. Campaign windows are `[start_day, end_day]` inclusive. | [V] |
| BR-12 | Products never sold (12) stay in the product dimension. | [V] |

## 7. Target model grain (proposal for Silver and Gold)

| Model | Grain | Feeds |
|---|---|---|
| `fct_sales_line` | basket × product | Q1–Q6, Q11–Q13 |
| `fct_basket` | basket | Q1, Q12 |
| `fct_campaign_target` | household × campaign | Q7–Q9 |
| `fct_coupon_redemption` | household × day × coupon × campaign | Q8, Q10 |
| `fct_promotion` | product × store × week (after BR-09) | Q13 |
| `dim_household` | household (2,500, with optional demographics) | all |
| `dim_product` | product (8,000, with path-based hierarchy) | all |
| `dim_store` | store (100, ID only) | all |
| `dim_date` | day 1–711 (synthetic date and week) | all |
| `dim_campaign` | campaign (30) | Q7–Q10 |
| `dim_coupon` | coupon_upc × campaign | Q8, Q10 |

The aggregate marts for trends and campaign lift (Q2, Q5, Q9) are specified in [`gold-design.md`](gold-design.md) §6.

## 8. Scope

**In scope:**
- Medallion pipeline: Bronze → Silver → Gold.
- Data-quality tests and reconciliation.
- A Power BI semantic model and an executive dashboard covering every **Must** question.

**Out of scope:**
- Predictive models (churn, propensity, uplift modelling).
- Real-time ingestion.
- Store-level operational analysis.
- Price elasticity, because the data has no list prices.
- Causal attribution of campaign effects beyond the observational comparison.

## 9. Assumptions and constraints

- The dataset is static: one historical snapshot. Incremental loads are not required, but the pipeline must be
  re-runnable.
- There are no calendar dates, store attributes, list prices or currency field **[V]**.
- Demographics are anonymised (`classification_1…5`). Only age group, homeowner and kids carry a business name;
  the rest stay generic.
- The data is synthetic, so it can be shared. The generated files are not committed: the generator recreates them
  exactly from a seed.

## 10. Acceptance criteria

1. Every **Must** question (Q1–Q4, Q7–Q9) can be answered from the Gold layer and appears in the dashboard.
2. **Reconciliation.** Total Sales Value, line count and basket count match Bronze → Silver → Gold, with documented
   exceptions only.
3. Every KPI in §5 has a single implementation (a dbt model or a semantic-model measure) and a written definition.
4. Each business rule in §6 is covered by at least one automated test or documented transformation.

## 11. Decisions

All approved by the project owner on 2026-12-14, as recommended.

| # | Decision | Approved resolution |
|---|---|---|
| D1 | Anchor date for the synthetic calendar (BR-06) | A fixed, clearly synthetic anchor such as `2020-01-01` (Wednesday), documented as synthetic |
| D2 | Household spend-trend method and threshold (§5) | ~~Compare halves (days 1–355 vs 356–711)~~. **Amended by G1 (2026-12-14):** compare days 120–415 vs 416–711, after the panel ramp-up ([`gold-design.md`](gold-design.md) F1). ±10% stays the stable band |
| D3 | Rule for duplicated promotion keys (BR-09) | Aggregate to one row per key, with `on_display` / `in_mailer` flags and the list of codes |
| D4 | Fuel treatment (BR-02) | Keep in sales, exclude from units, add an `is_fuel` flag |
| D5 | Campaign-lift method (Q9) | Weekly difference-in-differences: targeted vs non-targeted, baseline vs campaign window |
| D6 | Prioritisation | Confirm the Must / Should / Could split in §4 |

Decisions from the Silver validations ([`silver-design.md`](silver-design.md) §9), approved by the project owner on 2026-12-14:

| # | Decision | Approved resolution |
|---|---|---|
| V1 | Lines where the coupon exceeds the line value (Customer Paid < 0, 2,500 lines) | Keep the computed value so totals reconcile; flag the lines in Gold (`is_coupon_exceeds_value`) |
| V2 | Display code `A` (On the shelf) and Q13 | Counts as on display, following the source's definition; Gold exposes the display location so it can be filtered |
| V3 | Customer Paid Amount and Discount Rate formulas | Marked verified [V] (§5) |
