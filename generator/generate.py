"""Generate the synthetic dataset.

Usage (from the repository root, with the project venv):

    .venv\\Scripts\\python -m generator.generate --profile small
    .venv\\Scripts\\python -m generator.generate --profile demo --seed 42

Writes the eight source files, expected_counts.csv, ground_truth.json and run.json to data/synthetic/<profile>/.
The files are built in a temporary folder and replace the previous ones only if every check passes.
"""
from __future__ import annotations

import argparse
import hashlib
import json
import shutil
import time
from collections import Counter
from pathlib import Path

import numpy as np

from . import checks
from .campaigns import effect_on_visits, make_campaigns
from .common import OUTPUT_ROOT, PACKAGE_DIR, load_toml, stream, traffic_by_day
from .households import make_demographics, make_households
from .problems import plant_line_problems, plant_product_problems
from .products import make_products
from .promotions import make_promotions
from .shopping import choose_products, make_redemptions, make_trips, price_lines, visit_probability
from .truth import campaign_truth
from .write import write_all


def sha256(path: Path) -> str:
    with path.open("rb") as fh:
        return hashlib.file_digest(fh, "sha256").hexdigest()


def generate(profile_name: str, seed: int) -> Path:
    started = time.perf_counter()
    say = lambda text: print(f"[{time.perf_counter() - started:6.1f}s] {text}", flush=True)
    cfg, catalogue = load_toml("config.toml"), load_toml("catalogue.toml")
    profile, problems = cfg["profiles"][profile_name], cfg["problems"][profile_name]
    rng = lambda module: stream(seed, module)

    hh = make_households(cfg, profile, rng("households"))
    products = make_products(cfg, profile, problems, catalogue, rng("products"))
    camp = make_campaigns(cfg, profile, problems, hh, products, rng("campaigns"))
    promos = make_promotions(cfg, profile, problems, products, rng("promotions"))
    traffic = traffic_by_day(cfg)
    trips = make_trips(visit_probability(hh, cfg, traffic, effect_on_visits(cfg, hh, camp)), hh, cfg, profile, rng("trips"))
    redemptions = make_redemptions(cfg, hh, camp, trips, rng("redemptions"))
    say(f"{len(trips.day):,} trips, {len(redemptions):,} redemptions, {len(promos.week):,} promotion rows")

    trip, product, redeemed = choose_products(cfg, hh, products, promos, trips, redemptions, rng("baskets"))
    lines = price_lines(cfg, products, promos, trips, trip, product, redeemed, rng("prices"))
    plant_product_problems(products, problems, rng("product problems"))
    as_text = plant_line_problems(lines, products, problems, rng("line problems"))
    say(f"{len(lines.trip):,} receipt lines")

    out, work = OUTPUT_ROOT / profile_name, OUTPUT_ROOT / f".{profile_name}.tmp"
    shutil.rmtree(work, ignore_errors=True)
    work.mkdir(parents=True)
    write_all(work, products, camp, promos, trips, lines, as_text, redemptions,
              make_demographics(hh, cfg, profile, rng("demographics")), problems["coupon_duplicate_rows"], rng("coupon rows"))
    say("files written; reading them back")
    counts = checks.verify(work, cfg, profile, problems)
    say("all checks passed")

    with (work / "expected_counts.csv").open("w", encoding="ascii", newline="\n") as fh:
        fh.write("check_name,expected\n" + "".join(f"{k},{v}\n" for k, v in counts.items()))
    truth = {"note": "Planted answers. Lift figures are dollars per household and week. expected_did is what the "
                     "platform's difference-in-differences method would measure without random noise.",
             "household_trend": dict(sorted(Counter(hh.trend.tolist()).items())),
             "department_growth": {d["name"]: d["growth"] for d in catalogue["department"]},
             "campaigns": campaign_truth(cfg, hh, camp, traffic, trips, lines)}
    (work / "ground_truth.json").write_text(json.dumps(truth, indent=2) + "\n", encoding="utf-8", newline="\n")
    run = {"profile": profile_name, "seed": seed, "numpy": np.__version__,
           "inputs": {n: hashlib.sha256((PACKAGE_DIR / n).read_bytes().replace(b"\r\n", b"\n")).hexdigest()
                      for n in ("config.toml", "catalogue.toml")},
           "files": {p.name: sha256(p) for p in sorted(work.iterdir())}}
    (work / "run.json").write_text(json.dumps(run, indent=2) + "\n", encoding="utf-8", newline="\n")
    shutil.rmtree(out, ignore_errors=True)
    work.rename(out)
    say(f"done: {out}")
    return out


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--profile", choices=["small", "demo"], default="small")
    parser.add_argument("--seed", type=int, default=42)
    args = parser.parse_args()
    generate(args.profile, args.seed)


if __name__ == "__main__":
    main()
