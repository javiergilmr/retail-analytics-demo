"""Product master: hierarchy from the catalogue, brand, base price and popularity."""
from __future__ import annotations

from dataclasses import dataclass

import numpy as np

from .common import FUEL_DEPARTMENT

FUEL_PRODUCTS = 6
SIZES = {"OZ": [4, 6, 8, 10, 12, 14, 16, 20, 24, 32], "LB": [1, 2, 3, 5, 10], "CT": [2, 4, 6, 8, 12, 24, 36],
         "FL OZ": [8, 12, 16, 33, 64], "EA": [1]}


@dataclass
class Products:
    product_id: np.ndarray
    manufacturer: np.ndarray
    department: np.ndarray          # index into department_names
    department_names: list[str]
    department_weight: np.ndarray
    department_growth: np.ndarray
    commodity: np.ndarray           # text
    sub_commodity: np.ndarray       # text
    sub_key: np.ndarray             # unique department > commodity > sub-commodity number
    is_private: np.ndarray
    is_fuel: np.ndarray
    price_cents: np.ndarray
    popularity: np.ndarray          # within the department; 0 = never sold
    size: np.ndarray

    def __len__(self) -> int:
        return len(self.product_id)


def make_products(cfg: dict, profile: dict, problems: dict, catalogue: dict, rng: np.random.Generator) -> Products:
    departments = catalogue["department"]
    paths = []                      # one entry per sub-commodity
    for d, dep in enumerate(departments):
        for name, weight, low, high, subs in dep["commodities"]:
            for sub in subs:
                paths.append((d, name, sub, weight / len(subs), low, high))
    fuel_dep = [d["name"] for d in departments].index(FUEL_DEPARTMENT)

    n = profile["products"]
    share = np.array([departments[p[0]]["weight"] ** 0.5 * p[3] ** 0.5 if p[0] != fuel_dep else 0 for p in paths])
    per_path = 1 + rng.multinomial(n - len(paths) - (FUEL_PRODUCTS - 1), share / share.sum())
    per_path[[i for i, p in enumerate(paths) if p[0] == fuel_dep]] = FUEL_PRODUCTS
    key = np.repeat(np.arange(len(paths)), per_path)
    n = len(key)

    department = np.array([p[0] for p in paths])[key]
    is_fuel = department == fuel_dep
    is_private = rng.random(n) < np.array([d["private"] for d in departments])[department]
    low, high = np.array([p[4] for p in paths])[key], np.array([p[5] for p in paths])[key]
    price = np.exp(rng.uniform(np.log(low), np.log(high)))
    price = np.where(is_private & ~is_fuel, np.maximum(price * 0.82, low * 0.8), price)

    # Popularity: a few best sellers and a long tail inside every sub-commodity
    rank = np.empty(n)
    for k in range(len(paths)):
        idx = np.flatnonzero(key == k)
        rank[idx] = rng.permutation(len(idx)) + 1
    popularity = rank ** -cfg["shopping"]["popularity_exponent"]
    totals = np.bincount(key, popularity)
    popularity = popularity / totals[key] * np.array([p[3] for p in paths])[key]
    tail = np.flatnonzero((rank > 1) & ~is_fuel)
    popularity[rng.choice(tail, problems["products_never_sold"], replace=False)] = 0

    units = list(SIZES)
    size = np.array([f"{rng.choice(SIZES[u])} {u}" for u in rng.choice(units, n, p=[0.5, 0.15, 0.15, 0.1, 0.1])],
                    dtype=object)
    size[is_fuel] = " "
    manufacturer = np.where(is_private, 1, rng.integers(2, 400, n))
    ids = np.sort(rng.choice(np.arange(100_000, 1_000_000), n, replace=False))
    return Products(ids, manufacturer, department, [d["name"] for d in departments],
                    np.array([d["weight"] for d in departments], float), np.array([d["growth"] for d in departments], float),
                    np.array([p[1] for p in paths], dtype=object)[key],
                    np.array([p[2] for p in paths], dtype=object)[key],
                    key, is_private, is_fuel, np.round(price * 100).astype(np.int64), popularity, size)
