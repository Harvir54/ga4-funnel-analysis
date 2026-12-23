# Decisions Log

Copy the template for each key decision. Newest first.

## Template

### YYYY-MM-DD: Decision title

- **Question:**
- **Options:**
- **Choice:**
- **Why:**
- **Rejected, and why:**

## Decisions

### 2026-12-22: Test the funnel SQL locally on made-up data

- **Question:** How do we know the funnel SQL counts correctly?
- **Options:** (a) check the BigQuery results by eye, (b) compare the SQL with a separate Python version on made-up data.
- **Choice:** (b), in `pipeline/test_funnel_logic.py`.
- **Why:** The real data has no known right answer to compare with. Made-up data can also cover rare cases, like tied timestamps and skipped steps.
- **Rejected, and why:** (a) would miss a wrong number that still looks believable.
- **Known limit:** The tests run in SQLite, so they do not cover the part of each query that reads the raw GA4 table.

### 2026-12-21: Build one session-level dbt table for the funnel

- **Question:** What should the main dbt model contain?
- **Options:** (a) one row per session with the time of each step, (b) a pre-counted table with one row per step.
- **Choice:** (a), `fct_funnel_sessions`.
- **Why:** Any segment, date range or time between steps can be worked out from it without changing the model.
- **Rejected, and why:** (b) is smaller, but every new breakdown would need a model change.

### 2026-12-21: Count the funnel per session, with steps in order

- **Question:** What counts as moving from one funnel step to the next?
- **Options:** (a) any user who ever did the step, (b) steps in order per user, (c) steps in order per session.
- **Choice:** (c). A session is `user_pseudo_id` + `ga_session_id`, and each step must happen at or after the previous one.
- **Why:** It keeps a view from being linked to an unrelated purchase weeks later.
- **Rejected, and why:** (a) ignores order, so it isn't really a funnel. (b) credits people who come back later to buy, but links visits that may be unrelated.
- **Known limit:** Someone who views in one session and buys in another does not count as a conversion. Revisit if `sessions_any_order` in `analysis/02_ordered_funnel.sql` is much higher than `sessions`.
