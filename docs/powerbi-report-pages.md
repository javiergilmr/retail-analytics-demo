# Power BI: report pages

What each page of `powerbi/retail_analytics.Report` contains, and the values to check after a refresh or a change.
The design is in [`powerbi-design.md`](powerbi-design.md) §5. The pages are PBIR text files: close Power BI Desktop before
editing them, because saving from Desktop overwrites them.

The check values were calculated in SQL on the Gold tables of the synthetic database `retail_demo` (2026-12-21), **with no
filter selected**. They have not yet been compared with the refreshed report (see [`powerbi-design.md`](powerbi-design.md) §9). Filters with the same name are
synchronised between pages. *Sales Growth* always compares Period 2 with Period 1; *Households*,
*Average Days Between Trips* and *Median Recency Days* ignore the period filter.

## 1. Executive overview (Q1, Q3)

- **Filters:** Trend period, Spend trend, Department.
- **Content:** KPI cards; weekly sales, baskets and average basket value with the ramp-up marked; discounts by source.

**Check:**

| Sales Value | Baskets | Average Basket Value | Active Households | Discount Rate | Sales Growth |
|---:|---:|---:|---:|---:|---:|
| 10,220,319.84 | 275,883 | 37.05 | 2,500 | 7.8% | +5.4% |

Week 50: 101,843.93 in sales and 2,648 baskets. Loyalty 818,375.74, coupons 37,474.31.

## 2. Households (Q2, Q11, Q12)

- **Filters:** Trend period, Spend trend, Age group.
- **Content:** KPI cards; households by spend trend; spend and loyalty by trend; spend per household by age group; trend mix within each age group.

**Check:**

| Spend trend | Households | Spend per Household | Visit Frequency | Median Recency Days |
|---|---:|---:|---:|---:|
| Growing | 1,204 | 4,011.20 | 107.4 | 2 |
| Stable | 303 | 4,065.44 | 107.5 | 4 |
| Declining | 920 | 4,397.04 | 120.6 | 7 |
| Lapsed | 43 | 1,509.77 | 43.4 | 368 |
| Not classifiable | 30 | 1,626.91 | 38.9 | 3 |

Spend per household: 6,538.52 for age group 35-44 (the highest) and 3,356.71 for Unknown.

## 3. Categories (Q4, Q5, Q6)

- **Filters:** Trend period, Spend trend, Department.
- **Content:** Department–commodity matrix with share and growth; growth of the 8 largest departments by spend trend; weekly private label share without fuel.

**Check:**

| Department | Share | Growth | Growing | Declining |
|---|---:|---:|---:|---:|
| Grocery | 19.0% | +2.9% | +63.1% | −42.9% |
| Dairy & Eggs | 9.8% | +2.7% | +64.3% | −44.2% |
| Meat & Poultry | 9.8% | −5.9% | +47.9% | −47.6% |
| Beverages | 9.0% | +7.2% | +70.4% | −40.0% |
| Snacks & Candy | 7.8% | −0.4% | +59.3% | −44.7% |

Excluding fuel: National 7,533,637.05 (+5.2%), Private 2,388,464.66 (+6.9%).

## 4. Campaigns and coupons (Q7, Q8)

- **Filters:** Campaign type, Campaign.
- **Content:** KPI cards; campaign timeline; redemption rate by type; reach and redemption by campaign.

**Check:**

| | Targeted Households | Campaign Contacts | Redemption Rate |
|---|---:|---:|---:|
| Total | 1,553 | 8,938 | 14.6% |
| TypeA | 1,540 | 6,217 | 17.0% |
| TypeB | 951 | 1,826 | 10.0% |
| TypeC | 621 | 895 | 6.7% |

The households by type add up to more than 1,553 because some received several types. The first campaign is 1 (day
230). Campaign 29 has the highest redemption rate, 19.9%.

## 5. Campaign lift (Q9)

- **Filters:** Campaign type, Campaign.
- **Content:** Household-weighted summary cards; spend lift by campaign; group sizes, baselines and small-sample note by campaign.

**Check:**

| | Campaigns | Positive | Spend Lift | Spend Lift % | Targeted / Control baseline |
|---|---:|---:|---:|---:|---:|
| Total | 30 | 20 | +2.30 | +3.9% | 58.33 / 34.81 |
| TypeA | 6 | 6 | +3.12 | +5.9% | 53.07 / 34.90 |
| TypeB | 16 | 8 | −0.28 | −0.4% | 71.70 / 34.61 |
| TypeC | 8 | 6 | +1.85 | +2.7% | 67.57 / 34.61 |

The planted effects are +4.00 (TypeA), +1.05 (TypeB) and 0.00 (TypeC), so the figures above include the method's errors
(see [`synthetic-data-design.md`](synthetic-data-design.md) §9.4).

The note "Fewer than 50 households" appears on three campaigns: 2, 5 and 24.

## 6. Data quality

- **Filters:** Layer, Quality dimension.
- **Content:** KPI cards; tests by layer, dimension and model; run history (not affected by the filters).

**Check:** 232 tests, 0 not passing, 100.0%, last tested 2026-12-22 00:37 (UTC), in the full `dbt build` on `retail_demo`.
The time changes with every new run.

| gold | silver | intermediate | bronze | dq |
|---:|---:|---:|---:|---:|
| 96 | 113 | 16 | 5 | 2 |
