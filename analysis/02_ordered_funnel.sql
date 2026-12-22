-- 02_ordered_funnel.sql
-- Session-level funnel where steps must happen in order:
-- view_item -> add_to_cart -> begin_checkout -> purchase
-- Replaces the rough version in 01_exploration.sql (Q4), which ignored order.
--
-- Session = user_pseudo_id + ga_session_id. ga_session_id alone is not unique across users.
-- Trade-off: someone who views in one session and buys in a later one is not counted
-- as a conversion here. A per-user funnel would count them.

-- Q1: How many funnel events have no session ID?
-- Q2 leaves these events out, so check the share is small before trusting it.
SELECT
  event_name,
  COUNT(*) AS events,
  COUNTIF(
    (SELECT value.int_value FROM UNNEST(event_params) WHERE key = 'ga_session_id') IS NULL
  ) AS events_without_session
FROM `bigquery-public-data.ga4_obfuscated_sample_ecommerce.events_*`
WHERE event_name IN ('view_item', 'add_to_cart', 'begin_checkout', 'purchase')
GROUP BY event_name
ORDER BY events DESC;

-- Q2: How many sessions reach each step in order, and where is the biggest drop?
-- Each step uses its first event at or after the previous step's time.
-- ">=" rather than ">" because events can share a timestamp.
WITH raw_events AS (
  SELECT
    user_pseudo_id,
    (SELECT value.int_value FROM UNNEST(event_params) WHERE key = 'ga_session_id') AS session_id,
    event_name,
    event_timestamp
  FROM `bigquery-public-data.ga4_obfuscated_sample_ecommerce.events_*`
  WHERE event_name IN ('view_item', 'add_to_cart', 'begin_checkout', 'purchase')
),

events AS (
  SELECT *
  FROM raw_events
  WHERE user_pseudo_id IS NOT NULL
    AND session_id IS NOT NULL
),

viewed AS (
  SELECT user_pseudo_id, session_id, MIN(event_timestamp) AS step_time
  FROM events
  WHERE event_name = 'view_item'
  GROUP BY user_pseudo_id, session_id
),

carted AS (
  SELECT e.user_pseudo_id, e.session_id, MIN(e.event_timestamp) AS step_time
  FROM events AS e
  JOIN viewed AS prev
    ON e.user_pseudo_id = prev.user_pseudo_id
    AND e.session_id = prev.session_id
    AND e.event_timestamp >= prev.step_time
  WHERE e.event_name = 'add_to_cart'
  GROUP BY e.user_pseudo_id, e.session_id
),

checked_out AS (
  SELECT e.user_pseudo_id, e.session_id, MIN(e.event_timestamp) AS step_time
  FROM events AS e
  JOIN carted AS prev
    ON e.user_pseudo_id = prev.user_pseudo_id
    AND e.session_id = prev.session_id
    AND e.event_timestamp >= prev.step_time
  WHERE e.event_name = 'begin_checkout'
  GROUP BY e.user_pseudo_id, e.session_id
),

purchased AS (
  SELECT e.user_pseudo_id, e.session_id, MIN(e.event_timestamp) AS step_time
  FROM events AS e
  JOIN checked_out AS prev
    ON e.user_pseudo_id = prev.user_pseudo_id
    AND e.session_id = prev.session_id
    AND e.event_timestamp >= prev.step_time
  WHERE e.event_name = 'purchase'
  GROUP BY e.user_pseudo_id, e.session_id
),

-- One row per session per step reached in order.
steps_reached AS (
  SELECT 1 AS step_number, 'view_item' AS step, user_pseudo_id, session_id FROM viewed
  UNION ALL
  SELECT 2, 'add_to_cart', user_pseudo_id, session_id FROM carted
  UNION ALL
  SELECT 3, 'begin_checkout', user_pseudo_id, session_id FROM checked_out
  UNION ALL
  SELECT 4, 'purchase', user_pseudo_id, session_id FROM purchased
),

-- steps_reached is already one row per session, so COUNT(*) counts sessions.
funnel AS (
  SELECT
    step_number,
    step,
    COUNT(*) AS sessions,
    COUNT(DISTINCT user_pseudo_id) AS users
  FROM steps_reached
  GROUP BY step_number, step
),

-- Sessions with the event at all, in any order. A big gap between this and
-- "sessions" means many sessions skip or reorder steps, so the ordered rule
-- may be too strict or events may be missing from the tracking.
any_order AS (
  SELECT event_name, COUNT(*) AS sessions_any_order
  FROM (SELECT DISTINCT event_name, user_pseudo_id, session_id FROM events) AS s
  GROUP BY event_name
)

SELECT
  f.step_number,
  f.step,
  f.sessions,
  f.users,
  a.sessions_any_order,
  LAG(f.sessions) OVER (ORDER BY f.step_number) - f.sessions AS sessions_lost,
  ROUND(100 * SAFE_DIVIDE(f.sessions, LAG(f.sessions) OVER (ORDER BY f.step_number)), 1)
    AS pct_of_previous_step,
  ROUND(100 * SAFE_DIVIDE(f.sessions, FIRST_VALUE(f.sessions) OVER (ORDER BY f.step_number)), 1)
    AS pct_of_first_step
FROM funnel AS f
LEFT JOIN any_order AS a
  ON a.event_name = f.step
ORDER BY f.step_number;
