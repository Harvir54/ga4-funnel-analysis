# Project: GA4 Funnel Analysis

Portfolio project answering: "Where in the purchase funnel does the Google Merchandise Store lose the most users, and why?"

- Data: `bigquery-public-data.ga4_obfuscated_sample_ecommerce.events_*` (`event_params` is nested, use UNNEST)
- Stack: BigQuery (sandbox), dbt Core, SQL, Tableau, Python

## Folders

- `dbt/`: models and tests
- `analysis/`: SQL exploration and analysis
- `docs/`: decisions log, AI workflow notes
- `dashboard/`: dashboard files and links
- `pipeline/`: Python scripts

## Rules

- Never write credentials or keys into files.
- Always propose a plan before multi-file changes.
- Explain the trade-offs when there is more than one way to do something.
- I review every change before committing. Do not commit unless I ask.
