# GA4 Funnel Analysis

**Status: in progress**

## Business question

Where in the purchase funnel does the Google Merchandise Store lose the most users, and why?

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
