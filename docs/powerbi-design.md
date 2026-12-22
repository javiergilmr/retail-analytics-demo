# Phase 7 — Power BI Design

**Project:** Retail Analytics Platform
**Status:** APPROVED 2026-12-16 (decisions PB1–PB8). The semantic model is loaded and validated (§9);
the six report pages are written as
text ([`powerbi-report-pages.md`](powerbi-report-pages.md)) and were reviewed on screen by the project owner.
**Date:** 2026-12-16. Figures updated to the synthetic data on 2026-12-21.
**Inputs:**
- [`business-requirements.md`](business-requirements.md): questions Q1–Q13, KPI definitions (§5), acceptance criteria (§10)
- [`gold-design.md`](gold-design.md): the star schema and the KPI implementation map (§7)
- [`data-quality-design.md`](data-quality-design.md): the scorecard views (§4.7)

> **[V]** marks a fact verified on the synthetic database `retail_demo` on 2026-12-21. **[H]** marks an assumption to confirm in Power BI.

---

## 1. Purpose and scope

A semantic model and a six-page report that answer every **Must** question (Q1–Q4, Q7–Q9) and the **Should**
questions (Q5, Q6, Q11, Q12), with one definition per KPI.

**Out of scope:** the **Could** questions (Q10, Q13), row-level security, scheduled refresh, and publishing to the
Power BI service (PB7).

## 2. Findings that shape the design

| # | Finding | Impact |
|---|---|---|
| F1 | **`fct_basket` has no product key.** Filtering by department would leave the basket count unfiltered, so Average Basket Value by department would divide category sales by *all* baskets | Baskets and Active Households must switch to a distinct count over `fct_sales_line` when a product filter is active (§4.1) |
| F2 | **DAX `AVERAGE` doesn't accept a boolean column**, so `AVERAGE(has_redeemed)` in the Gold KPI map can't be written as such | The redemption rate is a ratio of row counts. The result is the same |
| F3 | **Campaign Reach has two meanings [V].** There are 8,938 household-campaign pairs but 1,553 distinct households | Two measures: Targeted Households (distinct) and Campaign Contacts (pairs) |
| F4 | **The average lift by campaign type is misleading [V].** The 16 TypeB campaigns range from −12.49 (campaign 4) to +12.14 (campaign 24, with 42 targeted households). As a simple average TypeB shows +1.05 per household-week; weighted by targeted households it is −0.28 | Lift is summarised with household weights, never as a simple average of campaigns. Three campaigns with fewer than 50 targeted households are flagged (§5, page 5) |
| F5 | **Targeted and control households are not alike [V].** Average baseline spend per household-week is 48–92 for targeted households and 31–38 for control | The lift page must show both baselines and the limitation, not just the result |
| F6 | **Weeks 1 and 102 are partial [V]:** 5 and 6 days of data | Weekly charts show weeks 2–101. Totals keep every day |
| F7 | **`dq_scorecard.is_latest_run` marks the latest invocation, even a partial one [V].** A run of only the 7 unit tests would replace the 232-test build as "latest" | The quality page reads the current state from `dq_latest_test_results` |
| F8 | **66 commodity names cover 77 department–commodity paths [V]** (BR-08) | Commodity is always shown inside the department hierarchy, never alone |
| F9 | **The only database login is `retail_admin`, a superuser [V]** | Power BI gets its own read-only role (PB2) |
| F10 | **All fuel is labelled `Private` [V].** Private Label Share is 26.3% with fuel and 24.1% without it | The KPI definition is unchanged. The brand visuals on page 3 exclude fuel and state both figures |

## 3. Semantic model

**Storage mode:** Import. The largest table is `fct_sales_line` with 2.0 M rows, and the data is static.

### 3.1 Tables

| Table | Rows | Role |
|---|---:|---|
| `gold.dim_date` | 719 | date table, on `synthetic_date` |
| `gold.dim_household` | 2,500 | dimension |
| `gold.dim_product` | 8,000 | dimension |
| `gold.dim_campaign` | 30 | dimension |
| `gold.fct_sales_line` | 1,968,089 | sales, discounts, product analysis |
| `gold.fct_basket` | 275,883 | baskets, visits |
| `gold.fct_campaign_target` | 8,938 | reach and redemption |
| `gold.mart_campaign_lift` | 30 | lift |
| `dq.dq_latest_test_results` | 232 | quality page, current state |
| `dq.dq_scorecard` | grows per run | quality page, history |

**Not imported:** `fct_promotion` (G4); `dim_store`, `dim_coupon`, `bridge_coupon_product` and
`fct_coupon_redemption`, which only serve out-of-scope questions; and `mart_household_week`, whose weekly figures
come from `fct_basket` and `dim_date`.

Columns no visual or measure needs are not imported, e.g. `transaction_time`, the source `quantity` and the hash keys.

### 3.2 Relationships

All are one-to-many, with a single filter direction from the dimension.

| From (one) | To (many) | Key |
|---|---|---|
| `dim_date` | `fct_sales_line`, `fct_basket` | `day_number` |
| `dim_household` | `fct_sales_line`, `fct_basket`, `fct_campaign_target` | `household_id` |
| `dim_product` | `fct_sales_line` | `product_id` |
| `dim_campaign` | `fct_campaign_target`, `mart_campaign_lift` | `campaign_id` |

`fct_sales_line` and `fct_basket` are not related to each other: they share the date and household dimensions.
The two quality tables stay disconnected.

### 3.3 Conventions

- Tables and columns get business names, e.g. `Household[Spend trend]`. Keys and technical columns are hidden.
- `*_rank` and `*_sort` columns are set as "sort by column".
- Measures live in one `_Measures` table, in display folders, each with a description.
- Implicit measures are disabled, so every number comes from a defined measure.
- Auto date/time is off. Labels say **"Synthetic date"** (BR-06), and the axes use week numbers.

## 4. Measures

### 4.1 KPI measures

| Measure | Definition |
|---|---|
| Sales Value | `SUM(fct_sales_line[sales_value])` |
| Customer Paid Amount, Loyalty Discount, Gross Shelf Value | `SUM` of the matching column |
| Coupon Discount | coupon + coupon match amounts |
| Discount Rate | (Loyalty Discount + Coupon Discount) ÷ Gross Shelf Value |
| Baskets | `COUNTROWS(fct_basket)`; under a product filter, `DISTINCTCOUNT(fct_sales_line[basket_id])` (F1) |
| Active Households | the same pattern on `household_id` (F1) |
| Average Basket Value | Sales Value ÷ Baskets |
| Units per Basket | `SUM(unit_quantity)` ÷ Baskets. Fuel counts as 0 units |
| Spend per Household, Visit Frequency | Sales Value, or Baskets, ÷ Active Households |
| Category Share | Sales Value ÷ Sales Value with product filters removed |
| Private Label Share | Sales Value of `Private` ÷ Sales Value |
| Sales Growth | Period 2 ÷ Period 1 − 1, on the equal 296-day periods (G1) |
| Targeted Households / Campaign Contacts | distinct households / rows in `fct_campaign_target` (F3) |
| Coupon Redemption Rate | contacts with `has_redeemed` ÷ Campaign Contacts (F2) |
| Campaign Start Day, Campaign Duration | `MIN` of the start day / `MAX` of the duration. They only position the bars of the campaign timeline |
| Household Share by Trend | Households ÷ the group's households in all spend trends |
| Spend Lift (weighted) | Σ(`spend_lift_did` × targeted households) ÷ Σ targeted households (F4) |
| Spend Lift % (weighted) | the same weighted lift ÷ the weighted targeted baseline |

The definitions match the requirements. F1 to F4 change **how** four entries of the Gold KPI map are written, so
that map is amended when PB4 is approved. *Promo Sales Share* belongs to Q13 and is left for later.

### 4.2 Reference values [V]

The DAX measures are accepted only if they return these values, computed in SQL on Gold. The query
`DAXQueries/Reference values.dax` in the semantic model compares them all:

| Measure | Total | Period 1 | Period 2 |
|---|---:|---:|---:|
| Sales Value | 10,220,319.84 | 4,408,634.86 | 4,646,469.29 |
| Baskets | 275,883 | 119,415 | 124,364 |
| Active Households | 2,500 | 2,470 | 2,457 |
| Average Basket Value | 37.05 | 36.92 | 37.36 |

| Measure | Value |
|---|---:|
| Customer Paid Amount | 10,185,517.53 |
| Loyalty Discount / Coupon Discount | 818,375.74 / 37,474.31 |
| Gross Shelf Value | 11,041,367.58 |
| Discount Rate | 7.75% |
| Units per Basket | 9.84 |
| Spend per Household / Visit Frequency | 4,088.13 / 110.35 |
| Private Label Share | 26.29% |
| Grocery: Category Share / Sales Growth / Baskets | 19.0% / +2.9% / 190,681 |
| Targeted Households / Campaign Contacts | 1,553 / 8,938 |
| Coupon Redemption Rate: all / A / B / C | 14.57% / 17.03% / 10.02% / 6.70% |
| Spend Lift (weighted): A / B / C | +3.12 / −0.28 / +1.85 |

Cross-check: Gross Shelf Value − Customer Paid Amount equals the total discounts exactly.

## 5. Report pages

| # | Page | Questions | Main content |
|---|---|---|---|
| 1 | **Executive overview** | Q1, Q3 | KPI cards; weekly sales and baskets, weeks 2–101, with the ramp-up marked; Average Basket Value; discount breakdown and rate |
| 2 | **Households** | Q2, Q11, Q12 | households and sales by spend trend; visit frequency and recency; spend per household by demographic attribute |
| 3 | **Categories** | Q4, Q5, Q6 | department and commodity matrix with share and growth; growth by department within each trend segment; private label share over time |
| 4 | **Campaigns and coupons** | Q7, Q8 | campaign timeline; targeted households; redemption rate by type and campaign |
| 5 | **Campaign lift** | Q9 | lift by campaign, sorted, with group sizes; targeted and control baselines; weighted summary |
| 6 | **Data quality** | — | current pass rate by layer and dimension; non-passing tests; run history |

**Shared rules:**
- Every page has its own filters. Pages 1–3 share trend period and spend trend, and add department or age group.
  Pages 4–5 use campaign type and campaign. Page 6 uses layer and quality dimension.
- **Ramp-up.** The weekly growth up to about week 18 is households joining the panel, not business growth. The chart
  marks it, and every growth figure uses Period 1 vs Period 2.
- **Demographics.** Page 2 states that they cover 900 households (36% of households, 47.5% of sales [V]), and shows
  `Unknown` as its own category.
- **Layout.** 1600 × 900 pages. A left panel holds the page navigation, the filters and a "Clear filters" button.
- **Theme.** Dark, from the owner's palette (`powerbi/theme.json`): page `#0D1B2A`, cards `#1B263B`, table highlights
  `#415A77`, text `#F4F1DE`. Money is sand `#D4C4A8`; counts and rates are sage `#778D7A`. Three tones are derived from
  the palette: muted text, hover and lines, and a darker sage behind text. Contrast on the cards is 13.3:1 for text, 8.8:1
  for sand and 4.2:1 for sage.
- **Accessibility.** The two data colours also differ in lightness (2.1:1). No meaning is carried by colour alone, and every visual has alt text.

**Page 5 must state its limits.** 20 of 30 campaigns show a positive spend lift [V], but the planted truth shows the
method is unreliable for weak campaigns (synthetic-data-design §9.4). The page carries this note:

> *Observed association, not a causal effect. Before each campaign, targeted households already spent 1.4 to 2.7
> times as much as the control group, so the two groups may not have evolved alike. Campaigns with fewer than
> 50 targeted households are shown but not interpreted individually.*

## 6. Project format and security

```
powerbi/
├── retail_analytics.pbip
├── retail_analytics.SemanticModel/     TMDL: tables, relationships, measures
├── retail_analytics.Report/            pages and visuals
└── theme.json
sql/security/01_powerbi_reader.sql      read-only role (PB2)
scripts/create_powerbi_reader.py        applies it, with the password from .env
```

- **PBIP, not PBIX.** A `.pbix` file embeds the imported data. PBIP stores the definitions as text, but Power BI also
  writes a local data cache (`.pbi/cache.abf`). `.gitignore` excludes `**/.pbi/`, `*.abf`
  and `*.pbix`, added **before** the first save.
- **Read-only role `powerbi_reader`:** `USAGE` and `SELECT` on `gold` and `dq` only. dbt recreates its tables on each
  build, so the script also sets default privileges for future tables. The SQL file contains no password: it comes from
  `.env`, like the existing one.
- **Connection.** Host, port and database are Power Query parameters. Power BI keeps the credentials in Windows, not in
  the project. The server has SSL off [V], so the connection probably needs "encrypt connection" unticked [H].

## 7. Acceptance checks

1. Every measure in §4.2 returns its reference value, in total and by period.
2. Every Must question is answered on a page (acceptance criterion 1).
3. No `.pbix`, `.abf` or credential is in Git.
4. The model refreshes with `powerbi_reader`, also after a `dbt build`.

## 8. Decisions for the project owner

| # | Decision | Options | Recommendation |
|---|---|---|---|
| PB1 | Project format | (a) PBIP with TMDL; (b) PBIX | **(a).** Reviewable in Git, and it keeps the dataset out of the repository |
| PB2 | Database access | (a) a read-only role `powerbi_reader`; (b) `retail_admin` | **(a).** A reporting tool shouldn't connect as a superuser |
| PB3 | Tables imported | (a) the 10 in §3.1; (b) all of Gold | **(a).** Only what the pages need; more can be added later |
| PB4 | Amend the Gold KPI map for F1–F4 | yes / no | **Yes.** The business definitions stay the same |
| PB5 | Report scope | (a) six pages, Must and Should; (b) Must only | **(a).** Gold already supports them |
| PB6 | Who builds what | (a) Claude writes the model, measures and theme as text, and you build the pages in Power BI Desktop from a page-by-page guide; (b) Claude also generates the report files; (c) you build everything | **(a).** You take part in the visible part of the portfolio, and the visuals are checked by eye as they are built |
| PB7 | Publishing | (a) keep it local for now and decide with the public repository; (b) publish to the web | **(a).** Publishing is decided at the end, together with the public repository |
| PB8 | Lift presentation | (a) all campaigns, household-weighted summary, limits stated; (b) leave the page out until the method improves | **(a).** Q9 is a Must, and an honest inconclusive result is a valid answer |

All eight recommendations were approved by the project owner on 2026-12-16. **PB6 was changed to (b) the same day** at the
owner's request: Claude also builds the pages, kept simple and minimalist, with filters on every page.

## 9. Model validation

**During development (2026-12-16)**
- **Load:** the 10 tables were refreshed with `powerbi_reader`, and every row count matched §3.1.
- **Measures:** `DAXQueries/Reference values.dax` returned **35 of 35 checks OK**, and no measure had errors.
- **Fixed on first load:** the two UTC timestamp columns of the quality tables failed to convert. The connector
  apparently returns them without a time zone, which the conversion required. The refreshed value was checked against the
  database, and two missing-timestamp checks were added to the query.
- **Role:** `powerbi_reader` reads `gold` and `dq` only. Access to `silver` and `ops` and all writes are denied.
- **Git:** the data cache is ignored, and no password appears in the project files.
- **Pages:** 94 page elements, with no overlaps, valid against Microsoft's published schema and Desktop's own formatting
  schema. Known limit: the two 30-campaign bar charts scroll, because Power BI enforces a minimum bar height.

**On the synthetic database (2026-12-21)**
- The `DatabaseName` parameter is `retail_demo`, every page shows "Synthetic data · fictional retailer" (SD5), and the notes
  carry the new figures.
- `Reference values.dax` holds the 33 values of §4.2 plus the two timestamp checks, calculated in SQL on Gold.
- **[V]** `powerbi_reader` keeps its access to `gold` and `dq` after a full `dbt build` (acceptance check 4).
- **Pending:** refreshing the model in Power BI Desktop and running the 35 checks on the new database.
