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

### 2026-12-23: Start the analysis on 26 November 2020

- **Question:** Which dates should the funnel use?
- **Options:** (a) the whole dataset, from 1 November, (b) only from the day add-to-cart tracking is steady.
- **Choice:** (b), 26 November 2020 to 31 January 2021.
- **Why:** The daily check in `analysis/02_ordered_funnel.sql` (Q3) shows almost no `add_to_cart` events on most days before 26 November.
- **Rejected, and why:** (a) has more data, but its cart numbers are wrong for the first weeks.
- **Known limit:** The period includes the holidays, when people were more likely to add to cart.

### 2026-12-23: Count a session as reaching a step if it did that step or a later one

- **Question:** What should happen to sessions that check out with no recorded add to cart?
- **Options:** (a) drop them, as the strict in-order funnel does, (b) treat checkout as proof that they passed the cart step.
- **Choice:** (b).
- **Why:** The strict funnel keeps only 2,738 of the 3,500 sessions that viewed an item and bought. The order of events is not reliable either.
- **Rejected, and why:** (a) counts real buyers as lost.
- **Known limit:** It cannot tell a missing event from a route that skips the cart. Both methods agree on the biggest drop.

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

*Partly replaced on 2026-12-23: still per session, but steps no longer have to be in order.*

- **Question:** What counts as moving from one funnel step to the next?
- **Options:** (a) any user who ever did the step, (b) steps in order per user, (c) steps in order per session.
- **Choice:** (c). A session is `user_pseudo_id` + `ga_session_id`, and each step must happen at or after the previous one.
- **Why:** It keeps a view from being linked to an unrelated purchase weeks later.
- **Rejected, and why:** (a) ignores order, so it isn't really a funnel. (b) credits people who come back later to buy, but links visits that may be unrelated.
- **Known limit:** Someone who views in one session and buys in another does not count as a conversion. Revisit if `sessions_any_order` in `analysis/02_ordered_funnel.sql` is much higher than `sessions`.
