"""Paths, configuration, random streams and the calendar."""
from __future__ import annotations

import tomllib
import zlib
from datetime import date, timedelta
from pathlib import Path

import numpy as np

PACKAGE_DIR = Path(__file__).resolve().parent
REPO_ROOT = PACKAGE_DIR.parent
OUTPUT_ROOT = REPO_ROOT / "data" / "synthetic"
FUEL_DEPARTMENT = "Fuel"


def load_toml(name: str) -> dict:
    with (PACKAGE_DIR / name).open("rb") as fh:
        return tomllib.load(fh)


def stream(seed: int, module: str) -> np.random.Generator:
    """An independent random stream per module: changing one module doesn't alter the others."""
    return np.random.default_rng(np.random.SeedSequence([seed, zlib.crc32(module.encode())]))


def week_of(day):
    """Source week rule (BR-05): week 1 is days 1-5, then 7-day weeks."""
    return (day + 1) // 7 + 1


def traffic_by_day(cfg: dict) -> np.ndarray:
    """Relative shop traffic per day: weekday, yearly wave and holidays. Index 0 is day 1."""
    cal = cfg["calendar"]
    anchor = date.fromisoformat(cal["anchor_date"])
    days = [anchor + timedelta(days=i) for i in range(cal["last_day"])]
    factor = np.array([cal["weekday_factor"][d.weekday()] for d in days])
    day_of_year = np.array([d.timetuple().tm_yday for d in days])
    factor = factor * (1 + cal["yearly_wave"] * np.cos(2 * np.pi * (day_of_year - 190) / 365.25))
    for month_day, before, extra in cal["holidays"]:
        month, dom = map(int, month_day.split("-"))
        for year in {d.year for d in days}:
            gap = np.array([(date(year, month, dom) - d).days for d in days])
            near = (gap >= 0) & (gap <= before)
            factor[near] *= 1 + extra * (1 - gap[near] / (before + 1))
    return factor
