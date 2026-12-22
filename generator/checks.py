"""Reads the written files back, as the platform will, and verifies them without using the generator's memory.

Returns the expected counts for the quality layer. Raises an error if a rule or a planted number is off.
"""
from __future__ import annotations

import csv
from collections import Counter, defaultdict
from decimal import Decimal
from pathlib import Path

PLANTED_CHECK = {                   # configuration key -> check name
    "coupon_duplicate_rows": "coupon exact duplicates removed",
    "promotion_duplicate_keys": "causal surplus rows aggregated",
    "positive_loyalty_discounts": "positive retail discounts (R-08)",
    "zero_quantity_lines": "zero-quantity lines",
    "products_blank_hierarchy": "products with unknown department (R-09)",
    "products_blank_size": "products without package size (R-11)",
    "products_never_sold": "products never sold (BR-12)",
    "coupon_exceeds_value_lines": "lines where coupon exceeds value (V1)",
    "coupon_codes_reused": "coupon codes reused across campaigns (R-05)",
}


def read(path: Path) -> list[dict]:
    with path.open(encoding="ascii", newline="") as fh:
        return list(csv.DictReader(fh))


def cents(text: str) -> int:
    return int((Decimal(text) * 100).to_integral_value())


def verify(out: Path, cfg: dict, profile: dict, problems: dict) -> dict[str, int | str]:
    errors: list[str] = []

    def rule(ok: bool, message: str) -> None:
        if not ok:
            errors.append(message)

    count: dict[str, int | str] = {}
    last_day = cfg["calendar"]["last_day"]
    (p1_start, p1_end), (p2_start, p2_end) = cfg["calendar"]["period_1"], cfg["calendar"]["period_2"]

    products = {r["PRODUCT_ID"]: r for r in read(out / "product.csv")}
    campaigns = {r["CAMPAIGN"]: r for r in read(out / "campaign_desc.csv")}
    targets = read(out / "campaign_table.csv")
    coupons = read(out / "coupon.csv")
    redemptions = read(out / "coupon_redempt.csv")
    people = read(out / "hh_demographic.csv")
    count["rows: product"], count["rows: campaign_desc"] = len(products), len(campaigns)
    count["rows: campaign_table"], count["rows: coupon"] = len(targets), len(coupons)
    count["rows: coupon_redempt"], count["rows: hh_demographic"] = len(redemptions), len(people)

    fuel = {p for p, r in products.items() if r["SUB_COMMODITY_DESC"] == "Gasoline"}
    count["fuel products (D4)"] = len(fuel)
    count["products with unknown department (R-09)"] = sum(r["DEPARTMENT"] == " " for r in products.values())
    count["products without package size (R-11)"] = sum(r["CURR_SIZE_OF_PRODUCT"] == " " for r in products.values())
    count["households with demographics"] = len({r["household_key"] for r in people})

    promotion_keys, store_weeks, promotion_rows = set(), set(), 0
    with (out / "causal_data.csv").open(encoding="ascii", newline="") as fh:
        reader = csv.reader(fh)
        next(reader)
        for product, store, week, display, mailer in reader:
            promotion_rows += 1
            promotion_keys.add((product, store, week))
            store_weeks.add((store, week))
            if display == "0" and mailer == "0" or product not in products:
                errors.append(f"invalid promotion row {product},{store},{week}")
    count["rows: causal_data"] = promotion_rows
    count["causal surplus rows aggregated"] = promotion_rows - len(promotion_keys)
    count["stores with promotion data"] = len({s for s, _ in store_weeks})

    total = Counter()
    baskets: dict[str, tuple] = {}
    lines, sold, days, stores = set(), set(), set(), set()
    household_weeks, trips_on = set(), set()
    spend = defaultdict(lambda: [0, 0])
    with (out / "transaction_data.csv").open(encoding="ascii", newline="") as fh:
        reader = csv.reader(fh)
        next(reader)
        for household, basket, day, product, quantity, sales, store, retail, time, week, coupon, match in reader:
            d, q = int(day), int(quantity)
            amount, loyalty, coupon_c, match_c = cents(sales), cents(retail), cents(coupon), cents(match)
            total["rows"] += 1
            lines.add((basket, product))
            if baskets.setdefault(basket, (household, day, store, time, week)) != (household, day, store, time, week):
                errors.append(f"basket {basket} has two contexts")
            if int(week) != (d + 1) // 7 + 1 or not 1 <= d <= last_day or int(time) % 100 > 59 or int(time) > 2359:
                errors.append(f"bad date or time in basket {basket}")
            if q < 0 or amount < 0 or coupon_c > 0 or match_c > 0:
                errors.append(f"bad amount in basket {basket}")
            if product not in products:
                errors.append(f"unknown product {product}")
            total["sales"] += amount
            total["units"] += 0 if product in fuel else q
            total["zero quantity"] += q == 0
            total["zero sales"] += amount == 0
            total["positive"] += loyalty > 0
            total["over"] += amount + coupon_c < 0
            total["residue"] += "E-" in sales
            total["residue loyalty"] += "E-" in retail
            total["covered"] += (store, week) in store_weeks
            total["promoted"] += (product, store, week) in promotion_keys
            sold.add(product); days.add(d); stores.add(store)
            household_weeks.add((household, int(week)))
            trips_on.add((household, day))
            if p1_start <= d <= p1_end:
                spend[household][0] += amount
            elif p2_start <= d <= p2_end:
                spend[household][1] += amount
            else:
                spend[household]
    rule(len(lines) == total["rows"], "a product appears twice in a basket")
    rule(days == set(range(1, last_day + 1)), "a day has no sales")
    rule(len(spend) == profile["households"], "a household has no purchases")
    rule(len(stores) == profile["stores"], "a store has no sales")

    count["rows: transaction_data"] = total["rows"]
    count["baskets"] = len(baskets)
    count["units sold (fuel excluded)"] = total["units"]
    count["sales value (cents)"] = total["sales"]
    count["zero-quantity lines"] = total["zero quantity"]
    count["zero-sales lines"] = total["zero sales"]
    count["positive retail discounts (R-08)"] = total["positive"]
    count["amounts in scientific notation (R-01)"] = total["residue"] + total["residue loyalty"]
    count["lines where coupon exceeds value (V1)"] = total["over"]
    count["lines in promotion-covered store-weeks"] = total["covered"]
    count["lines matching a promotion"] = total["promoted"]
    count["products never sold (BR-12)"] = len(products) - len(sold)

    first_week: dict[str, int] = {}
    for household, week in household_weeks:
        first_week[household] = min(week, first_week.get(household, week))
    last_week = (last_day + 1) // 7 + 1
    count["household-weeks (dense)"] = sum(last_week - w + 1 for w in first_week.values())
    count["household-weeks with purchases"] = len(household_weeks)

    trend = Counter()
    for before, after in spend.values():
        trend["Not classifiable" if before == 0 else "Lapsed" if after == 0 else "Growing" if after * 10 > before * 11
              else "Declining" if after * 10 < before * 9 else "Stable"] += 1
    for label in ("Growing", "Stable", "Declining", "Lapsed", "Not classifiable"):
        count[f"trend: {label}"] = trend[label]

    target_keys = {(r["household_key"], r["CAMPAIGN"]) for r in targets}
    rule(len(target_keys) == len(targets), "a household is targeted twice by a campaign")
    rule({h for h, _ in target_keys} <= set(spend), "a targeted household has no purchases")
    rule({r["household_key"] for r in people} <= set(spend), "demographics for an unknown household")
    rule(all(campaigns[r["CAMPAIGN"]]["DESCRIPTION"] == r["DESCRIPTION"] for r in targets), "campaign types differ")
    count["households ever targeted"] = len({h for h, _ in target_keys})
    count["truncated campaign windows"] = sum(int(c["END_DAY"]) > last_day for c in campaigns.values())

    coupon_rows = {(r["COUPON_UPC"], r["PRODUCT_ID"], r["CAMPAIGN"]) for r in coupons}
    coupon_keys = {(u, c) for u, _, c in coupon_rows}
    count["coupon exact duplicates removed"] = len(coupons) - len(coupon_rows)
    count["coupons (coupon_upc x campaign)"] = len(coupon_keys)
    count["coupon codes reused across campaigns (R-05)"] = sum(n > 1 for n in Counter(u for u, _ in coupon_keys).values())
    rule({p for _, p, _ in coupon_rows} <= set(products), "a coupon points to an unknown product")
    rule(all(len(u) == 11 and u.isdigit() for u, _ in coupon_keys), "a coupon code isn't 11 digits")

    keys = {(r["household_key"], r["DAY"], r["COUPON_UPC"], r["CAMPAIGN"]) for r in redemptions}
    rule(len(keys) == len(redemptions), "duplicate redemption")
    for household, day, upc, campaign in keys:
        c = campaigns[campaign]
        rule((upc, campaign) in coupon_keys and (household, campaign) in target_keys and (household, day) in trips_on
             and int(c["START_DAY"]) <= int(day) <= int(c["END_DAY"]), f"invalid redemption {household},{day},{upc}")

    for key, name in PLANTED_CHECK.items():
        rule(count[name] == problems[key], f"{name}: planted {problems[key]}, found {count[name]}")
    rule(count["zero-sales lines"] == problems["zero_quantity_lines"] + problems["zero_sales_with_quantity"],
         f"zero-sales lines: found {count['zero-sales lines']}")
    rule(count["amounts in scientific notation (R-01)"]
         == problems["scientific_notation_loyalty"] + problems["scientific_notation_sales"], "scientific notation count")
    rule((out / "hh_demographic.csv").read_bytes().count(b"\r\n") == len(people) + 1, "demographics should use CRLF")
    if errors:
        raise SystemExit(f"{len(errors)} check(s) failed:\n  " + "\n  ".join(errors[:20]))
    return count
