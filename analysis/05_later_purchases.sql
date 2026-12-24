-- 05_later_purchases.sql
-- Do sessions that end without a purchase really mean a lost customer?
-- Checks the known limit of the per-session funnel in 02: someone who views in one
-- session and buys in a later one is counted there as a drop-off.
--
-- Takes every session that viewed an item but had no purchase, and checks whether the
-- same user bought after it.
--
-- bought_later is a minimum. Sessions near the end of the data have little time left
-- to show a later purchase, and a user on a new device or browser looks like a new user.

-- Starts on 26 November 2020, when add_to_cart tracking became steady (see 02 Q3).
WITH raw_events AS (
  SELECT
    user_pseudo_id,
    (SELECT value.int_value FROM UNNEST(event_params) WHERE key = 'ga_session_id') AS session_id,
    event_name,
    event_timestamp
  FROM `bigquery-public-data.ga4_obfuscated_sample_ecommerce.events_*`
  WHERE _TABLE_SUFFIX BETWEEN '20201126' AND '20210131'
    AND event_name IN ('view_item', 'add_to_cart', 'begin_checkout', 'purchase')
),

sessions AS (
  SELECT
    user_pseudo_id,
    session_id,
    MAX(event_timestamp) AS last_event_time,
    MAX(CASE WHEN event_name IN ('add_to_cart', 'begin_checkout', 'purchase') THEN 1 ELSE 0 END) AS reached_cart,
    MAX(CASE WHEN event_name IN ('begin_checkout', 'purchase') THEN 1 ELSE 0 END) AS reached_checkout,
    MAX(CASE WHEN event_name = 'purchase' THEN 1 ELSE 0 END) AS reached_purchase
  FROM raw_events
  WHERE user_pseudo_id IS NOT NULL
    AND session_id IS NOT NULL
  GROUP BY user_pseudo_id, session_id
  HAVING MAX(CASE WHEN event_name = 'view_item' THEN 1 ELSE 0 END) = 1
),

last_purchases AS (
  SELECT user_pseudo_id, MAX(event_timestamp) AS last_purchase_time
  FROM raw_events
  WHERE event_name = 'purchase'
  GROUP BY user_pseudo_id
),

lost_sessions AS (
  SELECT
    CASE
      WHEN s.reached_checkout = 1 THEN 'begin_checkout'
      WHEN s.reached_cart = 1 THEN 'add_to_cart'
      ELSE 'view_item'
    END AS last_step_reached,
    CASE WHEN p.last_purchase_time > s.last_event_time THEN 1 ELSE 0 END AS bought_later
  FROM sessions AS s
  LEFT JOIN last_purchases AS p
    ON s.user_pseudo_id = p.user_pseudo_id
  WHERE s.reached_purchase = 0
)

SELECT
  last_step_reached,
  COUNT(*) AS lost_sessions,
  SUM(bought_later) AS bought_later,
  ROUND(100 * SAFE_DIVIDE(SUM(bought_later), COUNT(*)), 1) AS bought_later_pct
FROM lost_sessions
GROUP BY last_step_reached
ORDER BY lost_sessions DESC;
