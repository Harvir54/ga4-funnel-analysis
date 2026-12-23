-- 05_later_purchases.sql
-- Do sessions that end without a purchase really mean a lost customer?
-- Checks the known limit of the per-session funnel in 02: someone who views in one
-- session and buys in a later one is counted there as a drop-off.
--
-- Takes every session that viewed an item but did not finish the ordered funnel, and
-- puts it in exactly one group:
--   bought_out_of_order: has a purchase, but skipped or reordered a step
--   bought_later:        no purchase, but the same user bought after this session
--   no_purchase_seen:    neither
--
-- bought_later is a minimum. Sessions near the end of the data have little time left
-- to show a later purchase, and a user on a new device or browser looks like a new user.

WITH raw_events AS (
  SELECT
    user_pseudo_id,
    (SELECT value.int_value FROM UNNEST(event_params) WHERE key = 'ga_session_id') AS session_id,
    event_name,
    event_timestamp
  FROM `bigquery-public-data.ga4_obfuscated_sample_ecommerce.events_*`
  WHERE event_name IN ('view_item', 'add_to_cart', 'begin_checkout', 'purchase')
),

with_view AS (
  SELECT
    *,
    MIN(CASE WHEN event_name = 'view_item' THEN event_timestamp END)
      OVER (PARTITION BY user_pseudo_id, session_id) AS view_time
  FROM raw_events
  WHERE user_pseudo_id IS NOT NULL
    AND session_id IS NOT NULL
),

with_cart AS (
  SELECT
    *,
    MIN(CASE WHEN event_name = 'add_to_cart' AND event_timestamp >= view_time THEN event_timestamp END)
      OVER (PARTITION BY user_pseudo_id, session_id) AS cart_time
  FROM with_view
),

with_checkout AS (
  SELECT
    *,
    MIN(CASE WHEN event_name = 'begin_checkout' AND event_timestamp >= cart_time THEN event_timestamp END)
      OVER (PARTITION BY user_pseudo_id, session_id) AS checkout_time
  FROM with_cart
),

-- One row per session that viewed an item.
sessions AS (
  SELECT
    user_pseudo_id,
    session_id,
    MAX(event_timestamp) AS last_event_time,
    CASE
      WHEN MIN(checkout_time) IS NOT NULL THEN 'begin_checkout'
      WHEN MIN(cart_time) IS NOT NULL THEN 'add_to_cart'
      ELSE 'view_item'
    END AS last_step_reached,
    MAX(CASE WHEN event_name = 'purchase' THEN 1 ELSE 0 END) AS has_purchase,
    MAX(CASE WHEN event_name = 'purchase' AND event_timestamp >= checkout_time THEN 1 ELSE 0 END)
      AS finished_funnel
  FROM with_checkout
  WHERE view_time IS NOT NULL
  GROUP BY user_pseudo_id, session_id
),

-- Includes purchases with no session ID, since only the user and time matter here.
last_purchases AS (
  SELECT user_pseudo_id, MAX(event_timestamp) AS last_purchase_time
  FROM raw_events
  WHERE event_name = 'purchase'
  GROUP BY user_pseudo_id
),

lost_sessions AS (
  SELECT
    s.last_step_reached,
    CASE
      WHEN s.has_purchase = 1 THEN 'bought_out_of_order'
      WHEN p.last_purchase_time > s.last_event_time THEN 'bought_later'
      ELSE 'no_purchase_seen'
    END AS outcome
  FROM sessions AS s
  LEFT JOIN last_purchases AS p
    ON s.user_pseudo_id = p.user_pseudo_id
  WHERE s.finished_funnel = 0
)

SELECT
  last_step_reached,
  COUNT(*) AS lost_sessions,
  SUM(CASE WHEN outcome = 'bought_out_of_order' THEN 1 ELSE 0 END) AS bought_out_of_order,
  SUM(CASE WHEN outcome = 'bought_later' THEN 1 ELSE 0 END) AS bought_later,
  SUM(CASE WHEN outcome = 'no_purchase_seen' THEN 1 ELSE 0 END) AS no_purchase_seen,
  ROUND(100 * SAFE_DIVIDE(SUM(CASE WHEN outcome = 'bought_later' THEN 1 ELSE 0 END), COUNT(*)), 1)
    AS bought_later_pct
FROM lost_sessions
GROUP BY last_step_reached
ORDER BY lost_sessions DESC;
