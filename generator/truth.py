"""Known answers: what was planted, and what the platform's lift method should measure without random noise."""
from __future__ import annotations

import numpy as np

from .campaigns import Campaigns, effect_on_visits
from .households import Households
from .shopping import Lines, Trips, visit_probability


def campaign_truth(cfg: dict, hh: Households, camp: Campaigns, traffic: np.ndarray, trips: Trips, lines: Lines) -> list[dict]:
    last = cfg["calendar"]["last_day"]
    spend = np.bincount(trips.household[lines.trip], lines.sales / 100, len(hh))
    visits = np.bincount(trips.household, minlength=len(hh))
    per_trip = np.divide(spend, visits, out=np.zeros(len(hh)), where=visits > 0)

    def expected(effect):           # expected spend per household and day, accumulated over days
        daily = visit_probability(hh, cfg, traffic, effect) * per_trip[:, None]
        return np.concatenate([np.zeros((len(hh), 1)), np.cumsum(daily, axis=1)], axis=1)

    full = expected(effect_on_visits(cfg, hh, camp))
    bought = np.zeros(len(hh), bool)
    bought[trips.household] = True
    rows = []
    for i, kind in enumerate(camp.kind):
        start, end = int(camp.start[i]), int(min(camp.end[i], last))
        days = end - start + 1
        weeks = days / 7
        targets = camp.targets[i]
        busy = np.zeros(len(hh), bool)          # same control rule as int_campaign_lift_groups
        for j in range(len(camp)):
            if camp.start[j] <= end and camp.end[j] >= start - days:
                busy[camp.targets[j]] = True
        control = np.flatnonzero(~busy & bought)
        window = lambda total, who: ((total[who, end] - total[who, start - 1]) / weeks).mean()
        before = lambda who: ((full[who, start - 1] - full[who, start - 1 - days]) / weeks).mean()
        without = expected(effect_on_visits(cfg, hh, camp, skip=i))
        caused = window(full, targets) - window(without, targets)
        method = (window(full, targets) - before(targets)) - (window(full, control) - before(control))
        rows.append({"campaign": i + 1, "type": kind, "start_day": start, "end_day": int(camp.end[i]),
                     "targeted_households": len(targets), "control_households": int(len(control)),
                     "planted_effect": cfg["campaigns"]["effect"][kind],
                     "true_lift_per_household_week": round(float(caused), 4),
                     "expected_did_per_household_week": round(float(method), 4),
                     "expected_targeted_baseline": round(float(before(targets)), 4),
                     "expected_control_baseline": round(float(before(control)), 4)})
    return rows
