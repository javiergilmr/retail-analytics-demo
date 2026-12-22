"""Weekly promotions: which products are on offer, how deep, and where it was recorded."""
from __future__ import annotations

from dataclasses import dataclass

import numpy as np

from .common import week_of
from .products import Products

DISPLAY = np.array(list("12345679A"))
MAILER = np.array(list("ACDFHJLPXZ"))


@dataclass
class Promotions:
    active: np.ndarray              # week x product
    depth: np.ndarray               # week x product, share of the price
    product: np.ndarray             # recorded rows (causal_data.csv)
    store: np.ndarray
    week: np.ndarray
    display: np.ndarray
    mailer: np.ndarray


def make_promotions(cfg: dict, profile: dict, problems: dict, products: Products, rng: np.random.Generator) -> Promotions:
    s, weeks = cfg["shopping"], week_of(cfg["calendar"]["last_day"])
    can = (products.popularity > 0) & ~products.is_fuel
    active = (rng.random((weeks, len(products))) < profile["promoted_share"]) & can
    depth = rng.uniform(*s["promotion_discount"], active.shape)

    covered = np.sort(rng.choice(profile["stores"], profile["promo_stores"], replace=False))
    week, product = np.nonzero(active)
    n = len(week)
    week, product, store = np.repeat(week, len(covered)), np.repeat(product, len(covered)), np.tile(covered, n)
    keep = rng.random(len(week)) < s["store_coverage"]
    week, product, store = week[keep], product[keep], store[keep]
    n = len(week)
    where = rng.random(n)           # display only, mailer only, or both
    display = np.where(where < 0.45, DISPLAY[rng.integers(0, 9, n)], "0")
    mailer = np.where(where >= 0.45, MAILER[rng.integers(0, 10, n)], "0")
    both = where >= 0.80
    display[both] = DISPLAY[rng.integers(0, 9, both.sum())]

    # Data problem: the same product, store and week twice, with different display codes (D3)
    twice = rng.choice(np.flatnonzero(display != "0"), problems["promotion_duplicate_keys"], replace=False)
    other = np.where(display[twice] == "1", "2", "1")
    order = np.argsort(np.concatenate([np.arange(n), twice + 0.5]), kind="stable")
    join = lambda a, b: np.concatenate([a, b])[order]
    return Promotions(active, depth, join(product, product[twice]), join(store, store[twice]),
                      join(week, week[twice]) + 1, join(display, other), join(mailer, mailer[twice]))
