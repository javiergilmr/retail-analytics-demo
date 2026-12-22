# Phase 6 — Data Quality Design

**Project:** Retail Analytics Platform
**Status:** COMPLETE 2026-12-14. Design approved (DQ1–DQ7), implemented and run (§8).
**Date:** 2026-12-14. Figures updated to the synthetic data on 2026-12-21.
**Inputs:**
- [`business-requirements.md`](business-requirements.md): business rules BR-01 to BR-12, acceptance criteria (§10)
- [`silver-design.md`](silver-design.md) and [`gold-design.md`](gold-design.md): the existing tests
- `ops.ingestion_log`: the Bronze load audit (written by `ingestion/load_bronze.py`, see [`ingestion/README.md`](../ingestion/README.md))

> **[V]** marks a fact verified on the synthetic database `retail_demo` on 2026-12-21.

---

## 1. Purpose and scope

Phases 3–5 already test every layer. Phase 6 turns those tests into a **data-quality system**, with five parts:
- a severity policy, so that every failure has a defined consequence;
- a classification of every test by quality dimension;
- unit tests for the transformation logic, independent of the data;
- the missing checks, mainly cross-layer and Gold validity;
- a **persisted history** of results, with a scorecard that Power BI can show (Phase 7).

The checks are organised by these quality dimensions:

| Dimension | Question it answers | Typical test |
|---|---|---|
| Completeness | Is anything missing? | `not_null`, every day has sales, every Bronze row reached Silver |
| Uniqueness | Is the grain respected? | `unique`, `unique_combination_of_columns` |
| Validity | Are values in their domain? | `accepted_values`, `accepted_range`, format expressions |
| Integrity | Do references resolve? | `relationships`, composite references |
| Consistency | Do business rules hold? | week formula, one context per basket, campaign windows |
| Reconciliation | Do totals match across layers? | row counts and sales value from the log to Bronze, Silver and Gold |
| Known anomalies | Have documented counts drifted? | the documented-count tests (`warn`) |

**Out of scope:**
- **Freshness.** The dataset is a static snapshot (requirements §9). The load audit already records when and what
  was loaded.
- **Statistical anomaly detection**, and external tools such as Great Expectations or Soda. The project's tooling
  is dbt, and a second framework would duplicate it.
- **CI execution.** It belongs to Phase 8, because the raw data can't be published to a CI runner.

## 2. Current state [V]

204 data tests run with `dbt build`. 202 are `error` and 2 are `warn` (the documented-count tests).

| Layer | Tests | not_null | unique / combination | relationships | accepted values / range | expression | singular |
|---|---:|---:|---:|---:|---:|---:|---:|
| Bronze sources | 4 | — | — | — | 2 | 2 | — |
| Silver (incl. seeds) | 111 | 61 | 10 | 6 | 24 | 2 | 8 |
| Intermediate | 13 | 4 | 6 | — | 3 | — | — |
| Gold | 76 | 29 | 14 | 18 | 4 | 6 | 5 |
| **Total** | **204** | 94 | 30 | 24 | 33 | 10 | 13 |

The contracts on all 22 Silver and Gold tables and views also check every column's type at build time. The
Bronze loader reconciles each file's row count and checksum at load time, and records the result in
`ops.ingestion_log`.

### 2.1 Business-rule coverage (acceptance criterion 4)

| Rule | Covered by |
|---|---|
| BR-01 grain basket × product | grain uniqueness in Silver and Gold; `assert_basket_has_single_context` |
| BR-02 fuel | `unit_quantity` expression test; documented count (6 products) |
| BR-03 zero lines kept and flagged | documented counts (6,000 zero-quantity, 7,800 zero-sales) |
| BR-04 discount sign and rounding | coupon discount ranges (≤ 0); `assert_sales_value_reconciles`; documented count (12 positive retail discounts) |
| BR-05 week formula | `assert_week_number_matches_day`; `assert_dim_date_week_matches_transactions` |
| BR-06 synthetic date | `assert_dim_date_contiguous`; `synthetic_date` unique |
| BR-07 all households kept | fact → `dim_household` relationships; reconciliation of `dim_household` sales; documented count (900 with demographics) |
| BR-08 path-based hierarchy | hierarchy keys `not_null`; documented count (10 unknown departments). **The path logic itself is untested → unit test U5** |
| BR-09 promotion aggregation | grain uniqueness; Σ `source_row_count` reconciliation; documented count (1,500) |
| BR-10 coupon key and deduplication | grain uniqueness; reconciliation; `assert_redemptions_have_coupon_and_target` |
| BR-11 targeting and inclusive windows | `assert_redemptions_within_campaign_window`; `assert_campaign_target_type_matches_campaign`; lift group uniqueness |
| BR-12 never-sold products kept | documented count (12) |

Every rule is covered. BR-08 is covered only through its outputs, so U5 tests its logic.

## 3. Gaps

| # | Gap | Consequence |
|---|---|---|
| GAP-1 | **Results are not persisted.** `target/run_results.json` is overwritten on every run | No history and no scorecard; a regression can't be dated |
| GAP-2 | **Bronze is not reconciled with `ops.ingestion_log` inside dbt.** The loader checks counts only at load time | A manual change to a Bronze table after the load would go unnoticed |
| GAP-3 | **No unit tests for the transformation logic.** Tests only see the current data | Edge cases absent from the data are untested, e.g. a change of exactly +10% or a single purchase day |
| GAP-4 | **Gold measures have no range tests** | A sign or formula error in a Gold amount could pass |
| GAP-5 | **No temporal completeness check.** Today every day 1–711 and every week 1–102 has sales [V] | A missing day or week would not be detected |
| GAP-6 | **Tests are not classified by quality dimension** | No scorecard by dimension |
| GAP-7 | **The failing rows of singular tests are not kept** | Diagnosis needs the test re-run by hand |
| GAP-8 | **No written severity policy** | Inconsistent choices between `error` and `warn` |

## 4. Design

### 4.1 Severity policy (GAP-8)

| Severity | Used for | Consequence |
|---|---|---|
| **error** | structural guarantees: keys, references, domains, contracts, cross-layer reconciliation, business rules, unit tests | `dbt build` fails, and the downstream models are skipped (not rebuilt) |
| **warn** | **documented counts**: known anomalies, reductions and segment sizes that describe the data rather than guarantee it | the build continues; the warning is recorded and appears in the scorecard |

A test is `warn` only when its expected value is a documented observation that may legitimately change with new
data. Thresholds (`warn_if` / `error_if`) are used only where a tolerance is meaningful, e.g. the minimum lift
control group (§4.5).

### 4.2 Classification by dimension (GAP-6)

Each test's dimension is **derived automatically from its type**, so the 191 generic tests need no manual tags:

| Test type | Dimension |
|---|---|
| `not_null` | Completeness |
| `unique`, `unique_combination_of_columns` | Uniqueness |
| `accepted_values`, `accepted_range`, `expression_is_true` | Validity |
| `relationships` | Integrity |
| singular tests | from an explicit tag: `dq_consistency`, `dq_reconciliation`, `dq_completeness`, `dq_integrity` or `dq_anomaly` |
| unit tests | Logic, a separate category |

The **layer** is derived from the node the test depends on: Bronze source, Silver, intermediate or Gold.

### 4.3 Persisted results (GAP-1)

Two audit tables in schema `ops`, next to `ops.ingestion_log`:

| Table | Grain | Columns |
|---|---|---|
| `ops.dq_run` | one dbt invocation | `invocation_id` (PK), `command`, `target`, `started_at`, `finished_at`, `tests_total`, `tests_passed`, `tests_warned`, `tests_failed`, `tests_errored`, `tests_skipped` |
| `ops.dq_test_result` | test × invocation | `invocation_id` (FK), `test_unique_id`, `test_name`, `test_type`, `dq_dimension`, `layer`, `model_name`, `column_name`, `severity`, `status` (`pass` / `warn` / `fail` / `error` / `skipped`), `failures`, `execution_seconds`, `message` |

**Mechanism:** a dbt macro in `on-run-end` reads dbt's `results` object and inserts one `dq_run` row and one row per
executed test. It runs automatically after every `dbt build` or `dbt test`, with no extra dependency and no
separate script.

The tables are created by a versioned DDL script (`sql/ops/02_dq_results.sql`), applied the same way as the Bronze
DDL (DQ7). dbt writes to them but doesn't own them.

### 4.4 Failure capture (GAP-7)

dbt's `store_failures` is enabled for the **13 singular tests and the warn tests**, so their failing rows are kept
as tables in schema `dq` (one table per test, replaced on each run). Generic tests don't need it: their failures
identify a column and a value, and storing them would create ~190 tables.

### 4.5 New data tests (GAP-2, GAP-4, GAP-5)

| # | Test | Layer | Dimension | Severity |
|---|---|---|---|---|
| N1 | **Bronze = ingestion log.** Each Bronze table's row count equals `rows_loaded` of its current successful load (`ops.v_bronze_current_load`), and every row carries that load's `_batch_id` | Bronze | Reconciliation | error |
| N2 | `loyalty_discount_amount ≥ 0`, except lines with `has_positive_retail_disc` (10) | Gold | Validity | error |
| N3 | `coupon_discount_amount ≥ 0` and `coupon_match_discount_amount ≥ 0` | Gold | Validity | error |
| N4 | `gross_shelf_value ≥ 0`, except lines with `has_positive_retail_disc`. One such line is at −0.01 [V] | Gold | Validity | error |
| N5 | `recency_days ≥ 0`; `avg_days_between_trips ≥ 0`; `trend_change_pct ≥ −1` | Gold | Validity | error |
| N6 | Lift rates per household-week ≥ 0 | Gold | Validity | error |
| N7 | **Every day 1–711 has at least one basket, and every week 1–102 has sales** [V] | Gold | Completeness | error |
| N8 | Lift control group: warn below 500 households, error below 100. Today's minimum is 978 [V] | Gold | Validity | warn / error |

### 4.6 Unit tests (GAP-3)

dbt unit tests (`unit_tests:` in YAML) run a model's SQL on **small mocked inputs** and compare the output with an
expected table. They test the logic, including edge cases absent from the data, and don't depend on data volumes.

| # | Model | Cases |
|---|---|---|
| U1 | `stg_retail__transactions` | E-notation value → 0.00; `trans_time` 0 → 00:00 and 2359 → 23:59; the zero and positive-discount flags |
| U2 | `stg_retail__promotions` | a duplicated key is aggregated into one row; codes sorted; conflict flag; display `A` counts as on display |
| U3 | `int_household_trend` | exactly +10% → Stable; +10.01% → Growing; −10.01% → Declining; no period-1 spend → Not classifiable; no period-2 spend → Lapsed; ramp-up spend (day < 120) ignored |
| U4 | `dim_date` | week boundaries at days 1, 5, 6, 12, 13, 711, 712; `week_day_index`; `trend_period` labels |
| U5 | `dim_product` | the same commodity name under two departments gets two different `commodity_key` values (BR-08) |
| U6 | `int_campaign_lift_groups` | a household targeted by an overlapping campaign is excluded from the control group; a targeted household is never in control |
| U7 | `mart_campaign_lift` | a hand-computed DiD with 2 targeted and 2 control households, normalised by window days |

### 4.7 Scorecard (for Phase 7)

Two dbt views in schema `dq`, reading `ops.dq_test_result` as a dbt source:

- `dq_latest_test_results`: the most recent result of every test.
- `dq_scorecard`: pass rate and counts of warn, fail and error by layer × dimension, for the latest run and over
  time.

Power BI reads them for a data-quality page in Phase 7.

## 5. Expected result

| Item | Today | After Phase 6 |
|---|---:|---:|
| Data tests | 204 | ~220 (N1–N8) |
| Unit tests | 0 | 7 (U1–U7) |
| Results history | none | `ops.dq_run`, `ops.dq_test_result` |
| Stored failing rows | none | singular and warn tests, in schema `dq` |
| Scorecard | none | `dq.dq_scorecard` |

## 6. Proposed layout

```
sql/ops/02_dq_results.sql                     ops.dq_run, ops.dq_test_result (DDL, applied with approval)
dbt/retail_analytics/
├── macros/dq/log_dq_results.sql              on-run-end: inserts the run and test results
├── models/dq/                                schema "dq", views
│   ├── _dq__sources.yml                      source: ops.dq_test_result, ops.dq_run, ops.v_bronze_current_load
│   ├── dq_latest_test_results.sql
│   └── dq_scorecard.sql
├── models/**/_*__unit_tests.yml              U1–U7, next to each model's YAML
└── tests/dq/                                 N1, N7 (singular)
```

The changes to `dbt_project.yml` are: the `on-run-end` hook; `+schema: dq` and `+materialized: view` for
`models/dq`; and `store_failures` with `+schema: dq` for the singular and warn tests.

## 7. Decisions for the project owner

| # | Decision | Options | Recommendation |
|---|---|---|---|
| DQ1 | How to persist test results | (a) an `on-run-end` macro writing to `ops` tables; (b) the `elementary` package; (c) a Python script parsing `run_results.json` | **(a).** No new dependency, it runs automatically, and the logic is small and visible. (b) adds a package with dozens of models and its own schema. (c) needs an extra step after every run |
| DQ2 | Failing-row capture | (a) `store_failures` for singular and warn tests only, in schema `dq`; (b) all tests; (c) none | **(a).** Useful rows without ~190 extra tables |
| DQ3 | Add dbt unit tests U1–U7 | yes / no | **Yes.** They cover the logic and the edge cases that data tests can't |
| DQ4 | Dimension classification | (a) automatic by test type, plus tags on the 13 singular tests; (b) manual tags on every test | **(a).** No tagging of 191 generic tests, which a new test would easily miss |
| DQ5 | Add data tests N1–N8 | yes / no | **Yes.** They close the cross-layer, validity and temporal gaps |
| DQ6 | Scorecard views in schema `dq` | yes / no | **Yes.** The input for the Phase 7 data-quality page |
| DQ7 | Ownership of the `ops` DQ tables | (a) a versioned DDL script applied with approval, like `ops.ingestion_log`; (b) created by dbt in an `on-run-start` hook | **(a).** `ops` is the platform's audit schema, not a dbt output, and it should survive a `dbt` reset |

All seven recommendations were approved by the project owner on 2026-12-14.

## 8. Implementation results

**Applied:** `sql/ops/02_dq_results.sql` (2026-12-14, and again by `scripts/setup_database.py` for `retail_demo`). It was run twice, and the second run changed nothing, which confirms it
is idempotent.

**Full `dbt build` on `retail_demo` (2026-12-21): 266 / 266 PASS**, 0 warnings, 0 errors in 32 s. That is 3 seeds,
21 tables, 9 views, 225 data tests, 7 unit tests and the `on-run-end` hook.

| Item | Result |
|---|---|
| Data tests | 225 (204 existing + N1, N7, 17 range tests for N2–N6 and N8, 2 on the scorecard) |
| Unit tests | 7 (U1–U7), all passing |
| `ops.dq_run` | the build is recorded with 232 tests: 232 pass, 0 warn / fail / error / skipped |
| `ops.dq_test_result` | 232 rows. Each has a dimension (0 Unclassified) and a layer |
| Schema `dq` | 15 failing-row tables (the singular tests, empty when passing) and 2 views |

Latest scorecard, all at 100% pass:

| Layer | Completeness | Uniqueness | Validity | Integrity | Consistency | Reconciliation | Known anomalies | Logic |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| Bronze | — | — | 4 | — | — | 1 | — | — |
| Silver | 61 | 10 | 26 | 7 | 4 | 2 | 1 | 2 |
| Intermediate | 5 | 6 | 3 | — | — | — | — | 2 |
| Gold | 31 | 14 | 27 | 18 | 1 | 1 | 1 | 3 |
| dq | 1 | 1 | — | — | — | — | — | — |

Every test has a layer, including the unit tests (see issue 2 below).

**Issues found and fixed during implementation:**

1. **Lift rounding (found by U7).** `mart_campaign_lift` computed the DiD from unrounded rates, then stored each
   column at 4 decimals, so the stored DiD could differ from its stored components in the 4th decimal. The rates
   are now rounded to the contract scale first, which makes the DiD exact on the stored values (gold-design §6.2).
2. **Results attribution.**
   - A unit test may have no inputs (U4), so the macro now takes the layer from the tested model. dbt's `model`
     attribute is empty in `on-run-end`, so the macro reads the model from the test's unique id.
   - Source tests now record the source table as `model_name`.
   - Two early invocations kept the old attribution in the history. `dq_latest_test_results` always shows the
     latest result of each test.

**How to use it:**
- Every `dbt build` or `dbt test` (`.\scripts\dbt.ps1 build`) appends a run to `ops.dq_run` and `ops.dq_test_result`.
- When a singular test fails, inspect its rows in `dq.<test name>`.
- To run only the logic tests: `dbt test --select test_type:unit`.
- To run one dimension: e.g. `dbt test --select tag:dq_reconciliation` for the singular tests, or
  `test_name:relationships` for the generic ones.
