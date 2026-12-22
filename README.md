# Retail Analytics Platform

An end-to-end analytics platform for a fictional grocery retailer: raw files in, a tested dimensional model and a
Power BI report out. It uses a medallion architecture (Bronze, Silver, Gold), dbt, PostgreSQL and automated data-quality
checks.

> **All data is synthetic.** A generator in this repository creates the retailer, its customers and its campaigns, so
> every number you see is fictional. The file layout is inspired by dunnhumby's *The Complete Journey*. This project
> isn't affiliated with dunnhumby.

## What it answers

A commercial team needs one trusted definition of *sales*, *active customer* and *campaign effect*. The platform
answers the questions behind that, with the same KPI definitions everywhere:

- How do sales, baskets and average basket value change week by week, and how much is given away in discounts?
- Which households spend more or less over time, and who are they?
- Which departments drive sales and growth, and how do private label and national brands compare?
- Which campaigns and coupons work?
- Can the numbers be trusted? A scorecard shows the result of every data-quality test.

## The report

Six Power BI pages, all reading the Gold layer. The figures are fictional.

![Executive overview: sales, baskets, average basket value, discounts](docs/images/01-executive-overview.png)

| | |
|---|---|
| ![Households](docs/images/02-households.png) | ![Categories](docs/images/03-categories.png) |
| ![Campaigns and coupons](docs/images/04-campaigns-and-coupons.png) | ![Campaign lift](docs/images/05-campaign-lift.png) |
| ![Data quality](docs/images/06-data-quality.png) | |

## Architecture

```
generator/      synthetic source files (8 CSV) + known answers
     │
     ▼
Bronze          raw text, one table per file, full lineage           ingestion/  sql/
     │
     ▼
Silver          typed, deduplicated, validated                        dbt: models/staging
     │
     ▼
Gold            star schema + analytical marts                        dbt: models/marts
     │
     ├──▶ dq    quality scorecard (every test result is kept)         dbt: models/dq
     ▼
Power BI        semantic model + 6-page report                        powerbi/
```

| Layer | What it holds |
|---|---|
| **Bronze** | Every column as text, exactly as in the file, plus `_batch_id`, `_source_file`, `_source_row_number`. A load is all-or-nothing and its row counts must reconcile. |
| **Silver** | 8 staging models. Strict casting, exact duplicates removed, unknown values mapped to `UNKNOWN`, anomalies flagged and never deleted. |
| **Gold** | 6 dimensions, 5 facts, 1 bridge and 2 marts (`mart_campaign_lift`, `mart_household_week`), with enforced column contracts. |
| **Data quality** | 225 data tests and 7 unit tests. Each result is saved to `ops.dq_test_result`, and views in schema `dq` feed the report. |

## The synthetic data

The `demo` profile creates 2,500 households, 8,000 products, about 2 M sales lines, 2.2 M promotion rows and 30
campaigns over 711 days, for $10.2 M in sales.

The generator plants **known answers**, so the pipeline can be checked against the truth:

- **Data problems in exact numbers**: duplicated coupon rows, promotion keys with two codes, amounts in scientific
  notation, blank hierarchy levels, zero-quantity lines, and others. The tests fail if any count is off.
- **Household trends, department growth and campaign effects**, saved to `ground_truth.json`.

Because the generator never reads a real dataset, anyone can run the whole project. See
[`generator/README.md`](generator/README.md) and [`docs/synthetic-data-design.md`](docs/synthetic-data-design.md).

## Results

`dbt build` on the demo database: **266 of 266 checks pass** (21 tables, 9 views, 3 seeds, 225 data tests, 7 unit
tests, 0 warnings) in about 30 seconds.

### Campaign lift: what the method gets right and wrong

Campaign lift compares targeted and control households before and after each campaign (difference-in-differences, in
dollars per household and week). The generator knows the true effect, so the method can be graded:

| Campaign type | True effect | Measured |
|---|---:|---:|
| TypeA | +4.00 | +3.12 |
| TypeB | +1.05 | −0.28 |
| TypeC | 0.00 | +1.85 |

The method finds the strong campaigns and underestimates them by about a fifth. For weak or overlapping campaigns it is
**not reliable**: it gives TypeB the wrong sign and credits TypeC, which has no effect, with a lift. The error remains
without random noise, so it comes from the method. The lift page labels the figures as an observed association, not a causal effect. The likely
causes and a possible fix are in [`docs/synthetic-data-design.md`](docs/synthetic-data-design.md) §9.4.

## Quick start

Requirements: Windows with PowerShell, Python 3.13, Docker Desktop. Power BI Desktop is needed only to open the report.

```powershell
# 1. Python environment
python -m venv .venv
.venv\Scripts\python -m pip install -r requirements.txt

# 2. Settings: copy .env.example to .env, then set PGPASSWORD and POWERBI_PASSWORD, and this line:
#      PGDATABASE=retail_demo
copy .env.example .env

# 3. Database (PostgreSQL 17 in Docker, on 127.0.0.1:5433)
docker compose up -d
.venv\Scripts\python scripts\setup_database.py --database retail_demo

# 4. Source files, Bronze, and the read-only Power BI role
.venv\Scripts\python -m generator.generate --profile demo --seed 42
.venv\Scripts\python -m ingestion.load_bronze
.venv\Scripts\python scripts\create_powerbi_reader.py

# 5. Silver, Gold and quality checks
.\scripts\dbt.ps1 deps
.\scripts\dbt.ps1 build
```

To open the report, start Power BI Desktop with `powerbi/retail_analytics.pbip`, and enter the `powerbi_reader`
password when asked. The `ServerAddress` and `DatabaseName` parameters point to `127.0.0.1:5433` and `retail_demo`.

## Repository layout

| Folder | Content |
|---|---|
| `generator/` | Synthetic data generator, its configuration and checks |
| `ingestion/` | Bronze loader (checksums, all-or-nothing loads, reconciliation) |
| `sql/` | DDL for Bronze, the audit tables and the read-only role |
| `dbt/retail_analytics/` | Silver, Gold, quality models, seeds and tests |
| `powerbi/` | Power BI project: semantic model (46 measures) and report (6 pages) as text files |
| `scripts/` | Database setup, Power BI role, dbt wrapper |
| `docs/` | Requirements and the design of every layer |

## Documentation

Read in this order:

1. [`business-requirements.md`](docs/business-requirements.md): questions, KPI definitions and decisions
2. [`synthetic-data-design.md`](docs/synthetic-data-design.md): the data, and the known answers
3. [`silver-design.md`](docs/silver-design.md): cleaning and validation rules
4. [`gold-design.md`](docs/gold-design.md): the dimensional model and the KPI map
5. [`data-quality-design.md`](docs/data-quality-design.md): tests, scorecard and how results are stored
6. [`powerbi-design.md`](docs/powerbi-design.md) and [`powerbi-report-pages.md`](docs/powerbi-report-pages.md): the
   semantic model and each page

## Design choices worth knowing

- **Text first.** Bronze keeps every value as text, so a bad value can never stop a load. Silver casts strictly and
  fails the build instead of guessing.
- **Flag, don't delete.** Zero-quantity lines, positive discounts and coupons worth more than the line are kept and
  flagged, so totals reconcile to the source.
- **One definition per KPI.** Measures live in the semantic model only, and each one is checked against an independent
  SQL value (`powerbi/retail_analytics.SemanticModel/DAXQueries/Reference values.dax`).
- **No secrets in the repository.** Credentials come from a git-ignored `.env`, and Power BI connects with a role that
  can only read `gold` and `dq`.
- **Honest about limits.** The campaign-lift method is graded against the planted truth, and its weaknesses are
  documented.

## License

MIT. See [`LICENSE`](LICENSE).
