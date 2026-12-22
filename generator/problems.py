"""Plants the data problems in exact numbers (design section 3.3). Runs after everything else."""
from __future__ import annotations

from dataclasses import dataclass

import numpy as np

from .products import Products
from .shopping import Lines


@dataclass
class TextOverrides:
    """Lines whose zero amount is written as a floating-point residue, e.g. -1.38778E-16."""
    loyalty: np.ndarray
    sales: np.ndarray


def plant_product_problems(products: Products, problems: dict, rng: np.random.Generator) -> None:
    candidates = rng.permutation(np.flatnonzero(~products.is_fuel & (products.popularity > 0)))
    a = problems["products_blank_hierarchy"]
    b = a + problems["products_placeholder_commodity"]
    c = b + problems["products_placeholder_sub_commodity"]
    blank, no_commodity, no_sub = candidates[:a], candidates[a:b], candidates[b:c]
    products.department_text = np.array(products.department_names, dtype=object)[products.department]
    products.department_text[blank] = " "
    products.commodity[blank] = products.sub_commodity[blank] = " "
    products.commodity[no_commodity] = "NO COMMODITY DESCRIPTION"
    products.sub_commodity[no_sub] = "NO SUBCOMMODITY DESCRIPTION"
    already = np.flatnonzero(products.size == " ")
    others = np.setdiff1d(candidates, already)
    products.size[rng.choice(others, problems["products_blank_size"] - len(already), replace=False)] = " "


def plant_line_problems(lines: Lines, products: Products, problems: dict, rng: np.random.Generator) -> TextOverrides:
    fuel = products.is_fuel[lines.product]
    plain = rng.permutation(np.flatnonzero((lines.coupon == 0) & (lines.loyalty == 0) & ~fuel & ~lines.is_redemption))
    sizes = [problems[k] for k in ("zero_quantity_lines", "zero_sales_with_quantity", "positive_loyalty_discounts",
                                   "scientific_notation_loyalty")]
    cuts = np.cumsum(sizes)
    zero_quantity, zero_sales, positive, residue = np.split(plain[: cuts[-1]], cuts[:-1])

    lines.quantity[zero_quantity] = lines.gross[zero_quantity] = 0
    lines.loyalty[zero_sales] = lines.gross[zero_sales]             # fully discounted item
    lines.loyalty[positive] = -rng.integers(25, 300, len(positive))

    pool = np.flatnonzero(lines.coupon > 0)
    over = rng.choice(pool, problems["coupon_exceeds_value_lines"], replace=False)
    lines.coupon[over] = lines.sales[over] + rng.integers(1, 60, len(over))

    as_text = TextOverrides(np.zeros(len(lines.trip), bool), np.zeros(len(lines.trip), bool))
    as_text.loyalty[residue] = True
    as_text.sales[rng.choice(zero_quantity, problems["scientific_notation_sales"], replace=False)] = True
    return as_text
