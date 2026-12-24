# Dashboard

Tableau Public cannot connect to BigQuery, so the dashboard uses the CSV files in `data/`.
They hold query results copied from the BigQuery console on 23 December 2026.

| File | From | Period |
|---|---|---|
| `funnel_steps.csv` | `analysis/02_ordered_funnel.sql`, Q4 | 26 Nov 2020 to 31 Jan 2021 |
| `funnel_by_segment.csv` | Step counts from `analysis/07_opportunity_sizing.sql` | 26 Nov 2020 to 31 Jan 2021 |
| `weekly_trend.csv` | `analysis/08_weekly_trend.sql` | 1 Nov 2020 to 31 Jan 2021 |

## Planned layout

1. **Headline:** 71% of sessions that view an item leave without adding to cart.
2. **Funnel bars:** `funnel_steps.csv`, sessions per step, labelled with % of the previous step.
3. **New vs returning:** `funnel_by_segment.csv` filtered to `visitor_type`, showing the rate at each step.
4. **Device:** the same chart filtered to `device`, to show that it makes little difference.
5. **Weekly trend:** `weekly_trend.csv`, view-to-cart rate by week. Filter to `cart_tracking_complete = yes`.

In Tableau, work out rates as `SUM(step) / SUM(previous step)`. Do not average percentages.

**Link:** not published yet.
