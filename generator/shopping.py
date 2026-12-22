"""Shopping trips and receipt lines. All money is in whole cents."""
from __future__ import annotations

from dataclasses import dataclass

import numpy as np

from .campaigns import Campaigns
from .common import week_of
from .households import Households
from .products import Products
from .promotions import Promotions

OPENING = np.array([.3, .15, .1, .1, .2, .6, 1.5, 3, 4.5, 6, 7.5, 8, 8, 7.5, 7, 7.5, 9, 10, 9, 7, 5, 3.5, 2, .9])


@dataclass
class Trips:
    household: np.ndarray
    day: np.ndarray
    store: np.ndarray
    time: np.ndarray                # HHMM
    basket_id: np.ndarray


@dataclass
class Lines:
    trip: np.ndarray
    product: np.ndarray
    quantity: np.ndarray
    gross: np.ndarray
    loyalty: np.ndarray             # positive = discount
    match: np.ndarray
    coupon: np.ndarray
    is_redemption: np.ndarray

    @property
    def sales(self) -> np.ndarray:
        return self.gross - self.loyalty - self.match


def visit_probability(hh: Households, cfg: dict, traffic: np.ndarray, effect: np.ndarray) -> np.ndarray:
    return np.minimum(hh.activity(cfg) * traffic[None, :] * effect, 0.95)


def make_trips(probability: np.ndarray, hh: Households, cfg: dict, profile: dict, rng: np.random.Generator) -> Trips:
    goes = rng.random(probability.shape) < probability
    for d in np.flatnonzero(~goes.any(axis=0)):         # the calendar has no empty day
        goes[rng.choice(np.flatnonzero(probability[:, d] > 0)), d] = True
    household, day = np.nonzero(goes)
    n = len(household)
    hour = rng.choice(24, n, p=OPENING / OPENING.sum())
    time = hour * 100 + rng.integers(0, 60, n)
    order = np.lexsort((time, day))
    household, day, time = household[order], day[order] + 1, time[order]
    store = np.where(rng.random(n) < cfg["shopping"]["store_loyalty"], hh.home_store[household],
                     rng.integers(0, profile["stores"], n))
    return Trips(household, day, store, time, 30_000_000_000 + np.cumsum(rng.integers(50, 5_000, n)))


def make_redemptions(cfg: dict, hh: Households, camp: Campaigns, trips: Trips, rng: np.random.Generator):
    """Coupon redemptions: (trip, coupon, product). Only targeted households, on a trip inside the campaign."""
    by_household = np.argsort(trips.household, kind="stable")       # keeps day order inside each household
    bounds = np.searchsorted(trips.household[by_household], np.arange(len(hh) + 1))
    coupons = [np.flatnonzero(camp.coupon_campaign == i) for i in range(len(camp))]
    rows, seen = [], set()
    for i, kind in enumerate(camp.kind):
        for h in camp.targets[i][rng.random(len(camp.targets[i])) < cfg["campaigns"]["redeem_rate"][kind]]:
            mine = by_household[bounds[h]:bounds[h + 1]]
            mine = mine[(trips.day[mine] >= camp.start[i]) & (trips.day[mine] <= camp.end[i])]
            if not len(mine):
                continue
            for _ in range(1 + rng.poisson(cfg["campaigns"]["extra_redemptions"])):
                trip, coupon = int(rng.choice(mine)), int(rng.choice(coupons[i]))
                if (trip, coupon) not in seen:
                    seen.add((trip, coupon))
                    rows.append((trip, coupon, int(rng.choice(camp.coupon_products[coupon]))))
    return np.array(sorted(rows)).reshape(-1, 3)


def choose_products(cfg: dict, hh: Households, products: Products, promos: Promotions, trips: Trips,
                    redemptions: np.ndarray, rng: np.random.Generator):
    """(trip, product) pairs, unique, with redeemed products first in case of a tie."""
    s = cfg["shopping"]
    spread = s["trip_size_spread"] ** 2
    size = hh.lines_per_trip[trips.household] - 1
    count = 1 + rng.poisson(np.maximum(size, 0.2) * rng.gamma(1 / spread, spread, len(size)))
    trip = np.repeat(np.arange(len(size)), count)

    weight = products.department_weight / products.department_weight.sum()
    taste = rng.dirichlet(weight * s["department_taste"], len(hh))
    week = week_of(trips.day[trip]) - 1
    weeks = promos.active.shape[0]
    centre_1, centre_2 = (week_of(np.mean(cfg["calendar"][p])) for p in ("period_1", "period_2"))
    position = (np.arange(1, weeks + 1) - (centre_1 + centre_2) / 2) / (centre_2 - centre_1)
    drift = np.exp(position[:, None] * np.log1p(products.department_growth)[None, :])      # week x department
    department = np.empty(len(trip), dtype=np.int8)
    pick = rng.random(len(trip))
    for part in np.array_split(np.arange(len(trip)), 20):
        chance = np.cumsum(taste[trips.household[trip[part]]] * drift[week[part]], axis=1)
        department[part] = (pick[part, None] * chance[:, -1:] > chance).sum(axis=1).clip(0, len(weight) - 1)

    group = week * len(weight) + department
    order = np.argsort(group, kind="stable")
    bounds = np.searchsorted(group[order], np.arange(weeks * len(weight) + 1))
    by_department = [np.flatnonzero(products.department == d) for d in range(len(weight))]
    product = np.empty(len(trip), dtype=np.int64)
    draw = rng.random(len(trip))
    for w in range(weeks):
        brand = np.where(products.is_private, 1 + s["private_label_growth"] * w / weeks, 1.0)
        boosted = products.popularity * brand * (1 + s["promotion_boost"] * promos.active[w])
        for d, idx in enumerate(by_department):
            rows = order[bounds[w * len(weight) + d]:bounds[w * len(weight) + d + 1]]
            cumulative = np.cumsum(boosted[idx])
            product[rows] = idx[np.searchsorted(cumulative, draw[rows] * cumulative[-1], side="right")]

    trip, product = np.concatenate([redemptions[:, 0], trip]), np.concatenate([redemptions[:, 2], product])
    redeemed = np.arange(len(trip)) < len(redemptions)
    _, first = np.unique(trip * len(products) + product, return_index=True)
    trip, product, redeemed = trip[first], product[first], redeemed[first]

    # Every product meant to be sold appears at least once (BR-12 is planted as an exact number)
    missing = np.setdiff1d(np.flatnonzero(products.popularity > 0), product)
    extra = rng.choice(len(trips.day), len(missing), replace=False)
    trip, product = np.concatenate([trip, extra]), np.concatenate([product, missing])
    redeemed = np.concatenate([redeemed, np.zeros(len(missing), bool)])
    order = np.argsort(trip, kind="stable")
    return trip[order], product[order], redeemed[order]


def price_lines(cfg: dict, products: Products, promos: Promotions, trips: Trips, trip, product, redeemed,
                rng: np.random.Generator) -> Lines:
    s, n = cfg["shopping"], len(trip)
    day = trips.day[trip]
    week = week_of(day) - 1
    fuel = products.is_fuel[product]
    units = rng.choice([1, 2, 3, 4], n, p=[0.74, 0.17, 0.05, 0.04])
    gallons = np.clip(rng.normal(11, 3, n), 3, 22)
    price = products.price_cents[product] * (1 + s["yearly_price_increase"] * (day - 1) / 365)
    quantity = np.where(fuel, np.round(gallons * 1000).astype(np.int64), units)     # fuel isn't counted in units
    gross = np.round(np.where(fuel, price * gallons, np.round(price) * units)).astype(np.int64)

    card = rng.random(n) < s["loyalty_card_use"]
    promoted = promos.active[week, product]
    everyday = rng.random(n) < s["everyday_discount_share"]
    rate = np.where(promoted, promos.depth[week, product], np.where(everyday, rng.uniform(0.05, 0.10, n), 0.0))
    loyalty = np.round(gross * rate * (card & ~fuel)).astype(np.int64)

    has_coupon = redeemed | ((rng.random(n) < s["coupon_share"]) & ~fuel)
    value = np.where(has_coupon, np.array(s["coupon_values"])[rng.integers(0, len(s["coupon_values"]), n)], 0)
    matched = has_coupon & (value <= 100) & (rng.random(n) < s["coupon_match_share"])
    match = np.where(matched, np.minimum(value, s["coupon_match_max"]), 0)
    match = np.where(gross - loyalty - match >= value, match, 0)
    coupon = np.minimum(value, gross - loyalty - match)
    return Lines(trip, product, quantity, gross, loyalty, match, coupon, redeemed)
