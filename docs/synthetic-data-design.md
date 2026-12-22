# Synthetic Data Generator — Design

**Project:** Retail Analytics Platform
**Status:** Implemented and tested (§9). Decisions SD1–SD5 approved (§8).

> **[V]** marks a fact verified in the repository or the database. **[H]** marks an assumption or a hypothesis.

---

## 1. Purpose

Every number in this project comes from invented data, so anyone can clone the repository, run the whole platform and
show the result.

**Goals**
1. Eight source files with a fixed layout, so the loader, dbt and Power BI don't depend on how the data was made.
2. Fully reproducible: the same configuration and seed give identical files.
3. A believable retail story, with **known answers**: the generator records the effects it plants, so the platform can be
   checked against the truth. Real data can't offer that.
4. Light enough to run on a laptop.

**Out of scope:** real calendar dates, streaming or incremental loads, and conclusions about real shoppers. Synthetic
results demonstrate the platform, not the retail market.

## 2. Independence from real data

- The generator **reads no external dataset**, and no model is fitted to one.
- Parameters are round assumptions, written in `generator/config.toml` with a reason.
- Department, commodity and product names come from a catalogue written for this project (`generator/catalogue.toml`).
- Display and mailer descriptions (the two dbt seeds) are written in our own words.

The file layout (tables and column names) follows the common shape of retail loyalty data. The README states its
inspiration and that the project isn't affiliated with its author.

## 3. What is generated

### 3.1 Volumes

Generated rows [V]:

| File | `demo` profile | `small` profile | Grain |
|---|---:|---:|---|
| `transaction_data.csv` | 1,968,089 | 194,678 | basket × product |
| `causal_data.csv` | 2,192,395 | 54,854 | product × store × week, promoted only |
| `product.csv` | 8,000 | 1,000 | product |
| `coupon.csv` | 15,347 | 927 | coupon × product × campaign |
| `campaign_table.csv` | 8,938 | 313 | household × campaign |
| `coupon_redempt.csv` | 2,535 | 76 | household × day × coupon × campaign |
| `hh_demographic.csv` | 900 | 90 | household |
| `campaign_desc.csv` | 30 | 10 | campaign |

`demo` has 2,500 households and 100 stores. `small` has 250 households and 20 stores, for quick tests. The calendar is
711 days and 102 weeks in both, so every date rule and period keeps its meaning (D2, G1, BR-05).

### 3.2 How a shopper is simulated

1. **Households.** Each one gets a type (e.g. *large family*, *single*, *occasional*), a joining day, a visit rate, a
   basket size, a price sensitivity, favourite departments and a home store. Most join during the first 119 days, which
   creates a ramp-up.
2. **Spend trend.** Each household gets a gradual drift: growing, stable or declining. A few stop buying.
3. **Trips.** For each day, the visit rate, the weekday, the season and the drift decide whether the household shops, and
   at what time.
4. **Baskets.** Products are drawn by household preference and product popularity, with a few best sellers and a long
   tail. Promotions raise the chance of buying a product.
5. **Prices.** `sales_value = shelf price × units − loyalty discount − coupon match`. The manufacturer coupon is recorded
   separately, which keeps the approved KPI formulas (V3).
6. **Campaigns.** 30 campaigns of three types. Targeting deliberately favours households that spend more, as in real
   life, and leaves enough untargeted households for the control groups.
7. **Redemptions.** Only targeted households redeem, only coupons of that campaign, and only within its dates.

**Catalogue:** 13 departments, 66 commodities and 202 sub-commodities with readable names, such as *Fresh Produce*,
*Bakery* or *Fuel*. Brands are `National` and `Private`. Fuel is kept, sold under the store's own brand, so its special
handling still has a purpose (D4, powerbi-design F10).

**Demographics:** about 36% of households, with higher spenders more likely to be covered. Age appears as readable bands
(`18-24` … `65+`) → SD3.

### 3.3 Deliberate data problems

Clean data would leave the Silver and quality layers without a purpose. Each problem is planted in a **known, exact
number**, set in the configuration. The codes (`R-nn`) are used across the design documents:

| Problem | Code | Exercises |
|---|---|---|
| Exact duplicate coupon rows | R-04 | deduplication in Silver |
| The same promotion key with two display codes | R-03 | aggregation rule D3 |
| Amounts in scientific notation | R-01 | text Bronze and tolerant casting |
| Positive loyalty discounts | R-08 | flag |
| Lines with zero quantity or zero sales | R-06, R-07 | flags (BR-03) |
| Blank hierarchy, placeholder text, blank package size | R-09 – R-11 | mapping to `UNKNOWN` |
| One sub-commodity name under two commodities | R-12 | path-based keys (BR-08) |
| Coupon codes reused across campaigns | R-05 | composite key (BR-10) |
| Coupons worth more than the line | V1 | flag in Gold |
| Windows line endings in one file | R-14 | loader |
| Products never sold; a campaign ending after day 711 | BR-12, gold F2 | dimension coverage, window clipping |

## 4. Known answers

Alongside the CSV files, the generator writes `ground_truth.json` with what it planted: the spend effect of each campaign
type, the true trend of each household, and the effect of promotions.

| Planted effect | Value | Question |
|---|---|---|
| TypeA campaigns | +8% spend during the campaign | Q9 |
| TypeB campaigns | +3% | Q9 |
| TypeC campaigns | none | Q9 |
| Household trend | 45% growing, 20% stable, 33% declining, 2% lapsed | Q2 |
| Private label share | rising slowly over the two years | Q6 |
| Department growth | from −10% (Meat & Poultry) to +20% (Deli), relative to the total | Q4 |
| Promoted products | 3.2 times as likely to be chosen | Q13 |

**The most valuable check is comparing the measured lift with the planted one.** The result is reported either way (§9.4).
The planted values are not adjusted to make the result look good.

A known weakness of the method [H]: spend lift is measured in dollars, and targeted households spend more. If all spend
rises 5%, theirs rises by more dollars, which looks like lift.

## 5. Quality tests

- The generator writes `expected_counts.csv`, a dbt seed with one row per check and its expected value.
- **Problem counts** (§3.3) and **totals** (rows, baskets, units and sales) are compared exactly with that seed. The
  severity is `error`: with synthetic data, any difference is a bug.
- **Results of the analysis**, such as the number of *Growing* households, are recalculated from the written files by
  `checks.py`, independently of dbt, so they are also compared exactly. Their distance to the *planted* trend is reported,
  not tested, because purchases are random.
- Structural tests (keys, relationships, ranges, reconciliation) don't depend on the data source.

## 6. Architecture

```
generator/
├── README.md
├── config.toml          # seed, profiles, volumes, effects and data problems, each with its reason
├── catalogue.toml       # departments, commodities, sub-commodities, price ranges
├── households.py  products.py  campaigns.py  promotions.py
├── shopping.py          # trips, baskets, prices, discounts
├── problems.py          # plants the data problems
├── write.py             # CSV files, ground_truth.json, expected_counts.csv
└── generate.py          # command line
data/synthetic/<profile>/    # output, git-ignored
```

```powershell
.venv\Scripts\python -m generator.generate --profile demo --seed 42
```

- **Reproducible.** One seed, with an independent random stream per module, so changing one module doesn't alter the
  others. `numpy` is pinned, because results may differ between versions.
- **Safe.** It writes only inside `data/synthetic/`.
- **Verified before loading.** The command checks keys, references and planted counts, and fails if something is off.
- **Traceable.** The profile, seed and checksum of each file are recorded with the output. `ops.ingestion_log` records
  every load.

**Database:** the platform runs in a PostgreSQL database named by `PGDATABASE` (`retail_demo` in the examples). Power BI
reads it through the `DatabaseName` parameter.

## 7. Acceptance checks

1. Two runs with the same seed give files with the same checksums.
2. The loader reads the files without special settings.
3. `dbt build` ends with no errors, and every planted problem is detected in its exact number.
4. Measured and planted effects are compared and documented, whatever the result.
5. A clean clone runs from generation to Gold by following the README.

## 8. Decisions

| # | Decision | Options | Choice |
|---|---|---|---|
| SD1 | Volume | (a) ~2 M sales lines and ~2 M promotion rows; (b) tens of millions of promotion rows | **(a).** Enough to show the design, and anyone can run it on a laptop |
| SD2 | Planted campaign effects | (a) +8% / +3% / none; (b) none; (c) other values | **(a).** It includes a campaign type that doesn't work, which makes the analysis credible |
| SD3 | Demographics | (a) readable age bands, with the other attributes generic; (b) coded age groups; (c) make all attributes readable | **(a).** The age chart becomes clear in a demo, with a small mapping in Silver |
| SD4 | Dependency | (a) `numpy`; (b) standard Python only | **(a).** Much faster for millions of rows. No other library is needed |
| SD5 | How it is presented | (a) "Synthetic data · fictional retailer", visible on every Power BI page; (b) only in the README | **(a).** A client must never take the figures for real results |

## 9. Results

### 9.1 Generator

- All checks pass in both profiles, and two runs of `small` gave identical checksums **[V]**.
- The Bronze loader reads the eight `demo` files without code changes **[V]**.

**The story in the `demo` data [V]**

| Measure | Value |
|---|---:|
| Sales | $10.22 M |
| Baskets / average basket value | 275,883 / $37.05 |
| Discounts over shelf value | 7.8% |
| Growth, Period 2 vs Period 1 | +5.4% |
| Departments | Deli & Prepared Foods +26%, Fresh Produce +17%, Meat & Poultry −6% |
| Households growing / stable / declining | 1,204 / 303 / 920 |
| Households targeted | 1,553 of 2,500 |

### 9.2 Loading Bronze

- `scripts/setup_database.py --database retail_demo` creates the database and applies the DDL. It never drops or empties
  anything, so it can be run again safely.
- The loader loads the 8 files. **[V]** The row counts of every table, the sales total and the number of baskets match
  `expected_counts.csv`, and the 65 amounts in scientific notation arrive as written.
- `powerbi_reader` connects to the database, with access to `gold` and `dq` only.

### 9.3 dbt build

- 266 of 266 passed: 21 tables, 9 views, 3 seeds, 225 data tests, 7 unit tests; 0 warnings, 0 errors **[V]**.
- Every planted data problem is detected in its exact number.
- `powerbi_reader` still has read access to `gold` and `dq` after the build.
- Fuel sub-commodity is `Gasoline`, and age bands are `18-24` to `65+` with an explicit sort rank (the digits of the text
  would sort `65+` wrongly).

### 9.4 Planted and measured campaign lift (dollars per household and week) [V]

| Type | Campaigns | True effect | Expected from the method (no noise) | Measured in dbt |
|---|---:|---:|---:|---:|
| TypeA | 6 | +4.00 | +3.14 | +3.12 |
| TypeB | 16 | +1.05 | −1.07 | −0.28 |
| TypeC | 8 | 0.00 | +1.54 | +1.85 |

Weighted by targeted households. "Expected from the method" is the value the method would give without random noise.

**Decision: keep the method and document the limitation.** `mart_campaign_lift` stays as it is. What a reader of the
dashboard should know:
- The method (difference-in-differences in dollars, targeted vs. control households) finds the strong campaigns but
  underestimates them by about a fifth.
- For weak or overlapping campaigns it is not reliable: it gave TypeB the wrong sign and credited TypeC, which has no
  effect, with a lift. The error remains without noise, so it comes from the method, not from chance.
- Probable causes, not yet tested **[H]**: the baseline of a TypeB campaign often falls inside a TypeA campaign, so the
  household seems to fall back when the new one starts; and targeted households spend 1.5 to 2 times as much as the
  control group, so a general rise adds more dollars to them.
- Possible later improvement: compare percentages instead of dollars, and exclude households in overlapping campaigns
  from the baseline. This would change `mart_campaign_lift`, the Power BI measures and the reference values.

### 9.5 Power BI

- The `DatabaseName` parameter is `retail_demo`, and every page carries the label **"Synthetic data · fictional retailer"**
  (SD5).
- Figures in the notes are calculated from the database: before a campaign the targeted households spent 1.4 to 2.7 times
  as much as the control group; private label is 24.1% of sales without fuel and 26.3% with it; demographics cover 900 of
  2,500 households (47.5% of sales).
- `Reference values.dax` holds 33 expected values, calculated in SQL on the Gold tables (not through the Power BI model).
  The department check uses `Grocery`.
