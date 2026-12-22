"""Campaigns: calendar, targeted households, coupons and the planted effect on visits."""
from __future__ import annotations

from dataclasses import dataclass

import numpy as np

from .households import Households
from .products import Products


@dataclass
class Campaigns:
    kind: list[str]
    start: np.ndarray
    end: np.ndarray                 # may end after the last transaction day
    targets: list[np.ndarray]       # household indexes per campaign
    coupon_campaign: np.ndarray
    coupon_upc: np.ndarray
    coupon_products: list[np.ndarray]

    def __len__(self) -> int:
        return len(self.kind)


def make_campaigns(cfg: dict, profile: dict, problems: dict, hh: Households, products: Products,
                   rng: np.random.Generator) -> Campaigns:
    c, last_day = cfg["campaigns"], cfg["calendar"]["last_day"]
    kinds = [k for k, n in profile["campaigns"].items() for _ in range(n)]
    total = len(kinds)

    # Spread the largest type evenly, shuffle the rest around it
    slots = np.linspace(c["first_start_day"], c["last_start_day"], total).round().astype(int)
    big = np.linspace(0, total - 2, profile["campaigns"]["TypeA"]).round().astype(int)
    rest = rng.permutation([k for k in kinds if k != "TypeA"]).tolist()
    order = ["TypeA" if i in set(big.tolist()) else rest.pop() for i in range(total)]
    start = slots.copy()
    start[1:-1] += rng.integers(-4, 5, total - 2)
    length = np.array([rng.integers(c["days"][k][0], c["days"][k][1] + 1) for k in order])
    end = start + length - 1
    end[:-1] = np.minimum(end[:-1], last_day)
    end[-1] = last_day + 4          # the only campaign that ends after the last transaction day
    assert end.max() <= cfg["calendar"]["max_campaign_day"]

    # Targeting favours households that spend more, as in real life
    activity = hh.activity(cfg)
    small = set(rng.permutation([i for i, k in enumerate(order) if k != "TypeA"])[: profile["small_campaigns"]].tolist())
    targets = []
    for i, k in enumerate(order):
        spend_index = activity[:, start[i] - 2] * hh.lines_per_trip
        eligible = np.flatnonzero(hh.can_be_targeted & (spend_index > 0) & (hh.join_day < start[i] - 60))
        size = int(rng.integers(18, 45)) if i in small else int(rng.integers(*profile["targets"][k]))
        score = c["targeting_bias"] * np.log(spend_index[eligible]) + rng.gumbel(size=len(eligible))
        targets.append(np.sort(eligible[np.argsort(-score)[: min(size, len(eligible))]]))

    # Coupons: each one is valid for some products of one sub-commodity
    sellable = (products.popularity > 0) & ~products.is_fuel
    by_sub = [idx for k in range(products.sub_key.max() + 1)
              if len(idx := np.flatnonzero((products.sub_key == k) & sellable)) >= 2]
    owner = np.concatenate([np.full(profile["coupons"][k], i) for i, k in enumerate(order)])
    upc = rng.choice(np.arange(80_000_000_000, 80_900_000_000, 1_000), len(owner), replace=False)
    items = []
    for _ in owner:
        pool = by_sub[rng.integers(len(by_sub))]
        items.append(np.sort(rng.choice(pool, min(len(pool), int(rng.integers(4, 32))), replace=False)))

    # Data problem: the same coupon code in two campaigns (BR-10)
    reused = problems["coupon_codes_reused"]
    while True:
        pick = rng.choice(len(owner), 2 * reused, replace=False)
        donor, receiver = pick[:reused], pick[reused:]
        if (owner[donor] != owner[receiver]).all():
            break
        # resolve collisions by pairing sorted campaigns shifted by half
        both = pick[np.argsort(owner[pick], kind="stable")]
        donor, receiver = both[:reused], both[reused:]
        if (owner[donor] != owner[receiver]).all():
            break
    upc[receiver] = upc[donor]
    return Campaigns(order, start, end, targets, owner, upc, items)


def effect_on_visits(cfg: dict, hh: Households, camp: Campaigns, skip: int | None = None) -> np.ndarray:
    """Visit multiplier per household and day. Overlapping campaigns don't add up: the strongest one counts."""
    last_day = cfg["calendar"]["last_day"]
    effect = np.zeros((len(hh), last_day))
    for i, k in enumerate(camp.kind):
        if i == skip:
            continue
        window = slice(camp.start[i] - 1, min(camp.end[i], last_day))
        effect[camp.targets[i], window] = np.maximum(effect[camp.targets[i], window], cfg["campaigns"]["effect"][k])
    return 1 + effect
