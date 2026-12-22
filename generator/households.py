"""Households: type, visit rate, joining day, planted spend trend and demographics."""
from __future__ import annotations

from dataclasses import dataclass

import numpy as np

AGE_BANDS = ["18-24", "25-34", "35-44", "45-54", "55-64", "65+"]
AGE_BY_TYPE = {                     # chance of each age band
    "large family": [0.02, 0.22, 0.42, 0.26, 0.06, 0.02],
    "small family": [0.04, 0.32, 0.34, 0.18, 0.08, 0.04],
    "couple":       [0.07, 0.22, 0.12, 0.18, 0.22, 0.19],
    "single":       [0.16, 0.26, 0.14, 0.13, 0.13, 0.18],
    "occasional":   [0.20, 0.22, 0.15, 0.14, 0.14, 0.15],
}
SIZE_BY_TYPE = {"large family": ["4", "5+"], "small family": ["3", "4"], "couple": ["2"], "single": ["1"],
                "occasional": ["1", "2"]}


@dataclass
class Households:
    type_index: np.ndarray
    type_names: list[str]
    trips_per_day: np.ndarray
    lines_per_trip: np.ndarray
    join_day: np.ndarray
    last_day: np.ndarray
    trend: np.ndarray               # planted label
    log_change: np.ndarray          # planted log change, period 2 vs period 1
    home_store: np.ndarray
    can_be_targeted: np.ndarray

    def __len__(self) -> int:
        return len(self.join_day)

    def activity(self, cfg: dict) -> np.ndarray:
        """Visit rate per household and day from the planted trend, before traffic and campaigns."""
        (a1, a2), (b1, b2) = cfg["calendar"]["period_1"], cfg["calendar"]["period_2"]
        centre_1, centre_2 = (a1 + a2) / 2, (b1 + b2) / 2
        days = np.arange(1, cfg["calendar"]["last_day"] + 1)
        position = (days - (centre_1 + centre_2) / 2) / (centre_2 - centre_1)
        rate = self.trips_per_day[:, None] * np.exp(self.log_change[:, None] * position[None, :])
        active = (days[None, :] >= self.join_day[:, None]) & (days[None, :] <= self.last_day[:, None])
        return rate * active


def make_households(cfg: dict, profile: dict, rng: np.random.Generator) -> Households:
    h, t, n = cfg["households"], cfg["trend"], profile["households"]
    types = h["types"]
    kind = rng.choice(len(types), n, p=[x["share"] for x in types])
    trips = np.array([x["trips"] for x in types])[kind] / 7 * rng.lognormal(0, 0.35, n)
    lines = np.array([x["lines"] for x in types])[kind] * rng.lognormal(0, 0.25, n)

    join = 2 + np.floor(rng.beta(1.2, 1.9, n) * (h["ramp_up_days"] - 1)).astype(int)
    order = rng.permutation(n)
    first, late = round(n * h["first_day_share"]), max(1, round(n * h["late_joiner_share"]))
    join[order[:first]] = 1
    late_ids = order[first:first + late]
    join[late_ids] = rng.integers(cfg["calendar"]["period_2"][0], cfg["calendar"]["period_2"][0] + 150, late)

    labels = ["Growing", "Stable", "Declining", "Lapsed"]
    trend = np.array(labels, dtype=object)[rng.choice(4, n, p=[t["growing"], t["stable"], t["declining"], t["lapsed"]])]
    trend[late_ids] = "Not classifiable"
    change = np.zeros(n)
    growing, declining, lapsed = trend == "Growing", trend == "Declining", trend == "Lapsed"
    change[growing] = rng.uniform(*t["growing_change"], growing.sum())
    change[declining] = -rng.uniform(*t["declining_change"], declining.sum())
    last = np.full(n, cfg["calendar"]["last_day"])
    last[lapsed] = rng.integers(t["lapse_day"][0], t["lapse_day"][1] + 1, lapsed.sum())

    return Households(kind, [x["name"] for x in types], trips, lines, join, last, trend, change,
                      rng.integers(0, profile["stores"], n),
                      rng.random(n) >= cfg["campaigns"]["never_targeted_share"])


def make_demographics(hh: Households, cfg: dict, profile: dict, rng: np.random.Generator) -> list[tuple]:
    """Rows of hh_demographic.csv, in the column order of the manifest."""
    spend_index = np.log(hh.trips_per_day * hh.lines_per_trip)
    score = cfg["households"]["demographics_spend_bias"] * spend_index + rng.gumbel(size=len(hh))
    chosen = np.sort(np.argsort(-score)[: profile["demographics"]])
    centred = (spend_index - spend_index.mean()) / spend_index.std()
    rows = []
    for i in chosen:
        kind = hh.type_names[hh.type_index[i]]
        age = rng.choice(6, p=AGE_BY_TYPE[kind])
        family = "family" in kind
        size = str(rng.choice(SIZE_BY_TYPE[kind]))
        kids = {"3": "1", "4": "2", "5+": "3+"}.get(size, "None/Unknown") if family else "None/Unknown"
        level = int(np.clip(round(6 + 2.0 * centred[i] + rng.normal(0, 2)), 1, 12))
        owner = rng.choice(["Homeowner", "Probable Owner", "Probable Renter", "Renter", "Unknown"],
                           p=[0.42, 0.08, 0.08, 0.20, 0.22] if age >= 2 else [0.18, 0.06, 0.14, 0.42, 0.20])
        marital = rng.choice(["X", "Y", "Z"], p=[0.5, 0.2, 0.3] if kind != "single" else [0.1, 0.6, 0.3])
        group = {"large family": 5, "small family": 4, "couple": 3, "single": 1 + int(rng.random() < 0.5),
                 "occasional": 6}[kind]
        rows.append((AGE_BANDS[age], str(marital), f"Level{level}", str(owner), f"Group{group}", size, kids, i + 1))
    return rows
