# Synthetic data generator

Creates the platform's eight source files for a **fictional grocery retailer**. No real dataset is read or fitted: every
assumption is in `config.toml` and every product name in `catalogue.toml`. The design is in
[`docs/synthetic-data-design.md`](../docs/synthetic-data-design.md).

```powershell
.venv\Scripts\python -m generator.generate --profile small            # 250 households, for quick tests
.venv\Scripts\python -m generator.generate --profile demo --seed 42   # 2,500 households, about 2 M sales lines
```

Output goes to `data/synthetic/<profile>/`, which is git-ignored:

| File | Content |
|---|---|
| 8 source CSV files | Same names and columns as `ingestion/manifest.toml` |
| `expected_counts.csv` | Counts the quality tests must find |
| `ground_truth.json` | Planted answers: household trends, department growth and campaign effects |
| `run.json` | Profile, seed, numpy version and checksum of every file |

**Guarantees**
- The same configuration, seed and numpy version give identical files.
- The written files are read back and checked: keys, references, dates, and the exact number of each planted data problem.
  The previous output is replaced only if everything passes.
- It writes only inside `data/synthetic/`.

| Module | Content |
|---|---|
| `households.py` | Household types, visit rates, planted trends, demographics |
| `products.py`, `promotions.py` | Product master, popularity, weekly offers |
| `campaigns.py` | Calendar, targeting, coupons, planted effect |
| `shopping.py` | Trips, baskets, redemptions, prices and discounts |
| `problems.py` | Planted data problems |
| `truth.py`, `checks.py` | Known answers, and checks on the written files |
| `write.py`, `common.py`, `generate.py` | File output, shared helpers, command line |
