# dbt project — retail_analytics

Transforms the Bronze layer into Silver (`models/staging`, schema `silver`) and Gold (`models/marts`, schema `gold`)
in the `retail_analytics` PostgreSQL database.

## Run

From the repo root, always through the wrapper. It loads the `PG*` credentials from `.env` and points dbt at this
project and its `profiles.yml`:

```powershell
.\scripts\dbt.ps1 debug      # check connection and configuration
.\scripts\dbt.ps1 build      # run models + tests
```

## Conventions

- **Sources.** Bronze tables are declared in `models/staging/_bronze__sources.yml`.
- **Schemas.** Custom schema names are used literally (`silver`, `gold`); see `macros/generate_schema_name.sql`.
- **Business decisions.** The approved decisions from `docs/business-requirements.md` §11 (calendar anchor, trend
  thresholds, zero tolerance) are project `vars` in `dbt_project.yml`, never hard-coded in models.
- **Credentials.** None are stored in the repo; `profiles.yml` only references environment variables.
