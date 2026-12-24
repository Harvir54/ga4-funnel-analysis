# GA4 Funnel Analysis

**Status: in progress**

## Business question

Where in the purchase funnel does the Google Merchandise Store lose the most users, and why?

## Answer

**Before the cart.** 71% of sessions that view an item leave without adding anything to the cart.

- **New visitors do worse at every step.** 36% of their checkouts end in a purchase, against 62% for returning visitors. Most of that gap comes before payment.
- **Device makes little difference.** Desktop, mobile and tablet convert at almost the same rates.
- **Why is not proven.** The data shows where and who. The reasons need testing on the site.

Based on 55,502 sessions from 26 November 2020 to 31 January 2021. Earlier data is left out because add-to-cart was barely tracked. See [the full findings](docs/findings.md).

## Data

Google's public GA4 sample for the Google Merchandise Store, in BigQuery:
`bigquery-public-data.ga4_obfuscated_sample_ecommerce`

## Planned stack

- **BigQuery**: query the raw event data
- **dbt Core**: clean, model and test the data
- **SQL**: funnel and segment analysis
- **Tableau**: dashboard
- **Python**: supporting scripts

## Folders

| Folder | What goes in it |
|---|---|
| `dbt/` | Data models and tests |
| `analysis/` | SQL exploration and analysis |
| `docs/` | Decisions log and AI workflow notes |
| `dashboard/` | Dashboard files and links |
| `pipeline/` | Python scripts |

## How to run

**Analysis queries:** paste the files in `analysis/` into the BigQuery console and run them in number order.

| File | What it answers |
|---|---|
| `01_exploration.sql` | What is in the data? |
| `02_ordered_funnel.sql` | Which funnel step loses the most sessions? |
| `03_funnel_by_segment.sql` | Is the drop worse for some devices, visitors or channels? |
| `04_checkout_steps.sql` | Where inside checkout do sessions stop? |
| `05_later_purchases.sql` | Do "lost" users come back and buy later? |
| `06_funnel_by_category.sql` | Is the drop worse for some product categories? |
| `07_opportunity_sizing.sql` | Which group and step costs the most purchases? |
| `08_weekly_trend.sql` | Is the funnel stable over time? |

`02` to `07` start on 26 November 2020, except for the tracking checks. `06` found that the category data cannot be compared.

**Logic tests:** `python3 -m unittest pipeline/test_funnel_logic.py` checks the funnel SQL on made-up data. It needs no BigQuery access.

**dbt models** (needs Python, the `gcloud` CLI and a BigQuery project; the free sandbox works):

1. Install dbt: `pip install dbt-bigquery`
2. Copy `dbt/profiles.yml.example` to `~/.dbt/profiles.yml` and add your project ID.
3. Sign in: `gcloud auth application-default login`
4. From the `dbt/` folder, build the models and run the tests: `dbt build`

Sandbox tables expire after 60 days. Run `dbt build` again to recreate them.
