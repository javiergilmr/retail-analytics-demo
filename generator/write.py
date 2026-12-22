"""Writes the eight CSV files. Only text formatting happens here."""
from __future__ import annotations

from pathlib import Path

import numpy as np

from .campaigns import Campaigns
from .common import week_of
from .products import Products
from .promotions import Promotions
from .shopping import Lines, Trips

CHUNK = 200_000


def write_csv(path: Path, header: str, columns: list, newline: str = "\n") -> int:
    n = len(columns[0])
    with path.open("w", encoding="ascii", newline="") as fh:
        fh.write(header + newline)
        for i in range(0, n, CHUNK):
            texts = [list(map(str, np.asarray(c[i:i + CHUNK]).tolist())) for c in columns]
            fh.write(newline.join(map(",".join, zip(*texts))) + newline)
    return n


def money(cents: np.ndarray) -> np.ndarray:
    cents = np.asarray(cents)
    whole, rest = np.divmod(np.abs(cents), 100)
    sign = np.where(cents < 0, "-", "")
    return np.array([f"{s}{w}.{r:02d}" for s, w, r in zip(sign.tolist(), whole.tolist(), rest.tolist())], dtype=object)


def write_all(out: Path, products: Products, camp: Campaigns, promos: Promotions, trips: Trips, lines: Lines,
              as_text, redemptions: np.ndarray, demographics: list[tuple], duplicate_coupons: int,
              rng: np.random.Generator) -> None:
    campaign_id = np.arange(1, len(camp) + 1)
    kind = np.array(camp.kind, dtype=object)
    write_csv(out / "campaign_desc.csv", "DESCRIPTION,CAMPAIGN,START_DAY,END_DAY", [kind, campaign_id, camp.start, camp.end])

    owner = np.repeat(np.arange(len(camp)), [len(t) for t in camp.targets])
    write_csv(out / "campaign_table.csv", "DESCRIPTION,household_key,CAMPAIGN",
              [kind[owner], np.concatenate(camp.targets) + 1, campaign_id[owner]])

    row = np.repeat(np.arange(len(camp.coupon_upc)), [len(p) for p in camp.coupon_products])
    items = np.concatenate(camp.coupon_products)
    pick = np.sort(np.concatenate([np.arange(len(row)), rng.choice(len(row), duplicate_coupons, replace=False)]))
    row, items = row[pick], items[pick]         # exact duplicate rows
    write_csv(out / "coupon.csv", "COUPON_UPC,PRODUCT_ID,CAMPAIGN",
              [camp.coupon_upc[row], products.product_id[items], campaign_id[camp.coupon_campaign[row]]])

    trip, coupon = redemptions[:, 0], redemptions[:, 1]
    write_csv(out / "coupon_redempt.csv", "household_key,DAY,COUPON_UPC,CAMPAIGN",
              [trips.household[trip] + 1, trips.day[trip], camp.coupon_upc[coupon], campaign_id[camp.coupon_campaign[coupon]]])

    write_csv(out / "hh_demographic.csv",
              "classification_1,classification_2,classification_3,HOMEOWNER_DESC,classification_5,classification_4,"
              "KID_CATEGORY_DESC,household_key",
              [np.array(c, dtype=object) for c in zip(*demographics)], newline="\r\n")

    write_csv(out / "product.csv",
              "PRODUCT_ID,MANUFACTURER,DEPARTMENT,BRAND,COMMODITY_DESC,SUB_COMMODITY_DESC,CURR_SIZE_OF_PRODUCT",
              [products.product_id, products.manufacturer, products.department_text,
               np.where(products.is_private, "Private", "National"), products.commodity, products.sub_commodity, products.size])

    sales, loyalty = money(lines.sales), money(-lines.loyalty)
    sales[as_text.sales] = "5.55112E-17"
    loyalty[as_text.loyalty] = "-1.38778E-16"
    t = lines.trip
    write_csv(out / "transaction_data.csv",
              "household_key,BASKET_ID,DAY,PRODUCT_ID,QUANTITY,SALES_VALUE,STORE_ID,RETAIL_DISC,TRANS_TIME,WEEK_NO,"
              "COUPON_DISC,COUPON_MATCH_DISC",
              [trips.household[t] + 1, trips.basket_id[t], trips.day[t], products.product_id[lines.product], lines.quantity,
               sales, trips.store[t] + 1, loyalty, trips.time[t], week_of(trips.day[t]), money(-lines.coupon), money(-lines.match)])

    write_csv(out / "causal_data.csv", "PRODUCT_ID,STORE_ID,WEEK_NO,display,mailer",
              [products.product_id[promos.product], promos.store + 1, promos.week, promos.display, promos.mailer])
