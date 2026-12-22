-- 03_funnel_by_segment.sql
-- Does the biggest drop hit everyone equally, or mostly certain groups?
-- Same ordered, session-level funnel as 02_ordered_funnel.sql, split by:
--   device:       desktop, mobile, tablet
--   visitor_type: new (the user's first session) or returning
--   first_medium: how the user FIRST found the store (organic, cpc, ...).
--                 traffic_source is about the user, not this session's own source.
--
-- These differences show where to look, not what caused the drop.

WITH raw_events AS (
  SELECT
    user_pseudo_id,
    (SELECT value.int_value FROM UNNEST(event_params) WHERE key = 'ga_session_id') AS session_id,
    (SELECT value.int_value FROM UNNEST(event_params) WHERE key = 'ga_session_number') AS session_number,
    event_name,
    event_timestamp,
    device.category AS device_category,
    traffic_source.medium AS first_medium
  FROM `bigquery-public-data.ga4_obfuscated_sample_ecommerce.events_*`
  WHERE event_name IN ('view_item', 'add_to_cart', 'begin_checkout', 'purchase')
),

-- Each step's time is its first event at or after the previous step's time.
-- Window functions keep this to one pass, instead of one join per step as in 02.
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
-- MIN picks one value in case a session has more than one.
sessions AS (
  SELECT
    user_pseudo_id,
    session_id,
    MIN(device_category) AS device_category,
    MIN(first_medium) AS first_medium,
    MIN(session_number) AS session_number,
    MAX(CASE WHEN cart_time IS NOT NULL THEN 1 ELSE 0 END) AS reached_cart,
    MAX(CASE WHEN checkout_time IS NOT NULL THEN 1 ELSE 0 END) AS reached_checkout,
    MAX(CASE WHEN event_name = 'purchase' AND event_timestamp >= checkout_time THEN 1 ELSE 0 END)
      AS reached_purchase
  FROM with_checkout
  WHERE view_time IS NOT NULL
  GROUP BY user_pseudo_id, session_id
),

session_segments AS (
  SELECT 'device' AS segment, COALESCE(device_category, '(unknown)') AS segment_value,
    reached_cart, reached_checkout, reached_purchase
  FROM sessions
  UNION ALL
  SELECT 'visitor_type',
    CASE
      WHEN session_number = 1 THEN 'new'
      WHEN session_number > 1 THEN 'returning'
      ELSE '(unknown)'
    END,
    reached_cart, reached_checkout, reached_purchase
  FROM sessions
  UNION ALL
  SELECT 'first_medium', COALESCE(first_medium, '(unknown)'),
    reached_cart, reached_checkout, reached_purchase
  FROM sessions
)

SELECT
  segment,
  segment_value,
  COUNT(*) AS view_sessions,
  SUM(reached_cart) AS cart_sessions,
  SUM(reached_checkout) AS checkout_sessions,
  SUM(reached_purchase) AS purchase_sessions,
  ROUND(100 * SAFE_DIVIDE(SUM(reached_cart), COUNT(*)), 1) AS view_to_cart_pct,
  ROUND(100 * SAFE_DIVIDE(SUM(reached_checkout), SUM(reached_cart)), 1) AS cart_to_checkout_pct,
  ROUND(100 * SAFE_DIVIDE(SUM(reached_purchase), SUM(reached_checkout)), 1) AS checkout_to_purchase_pct,
  ROUND(100 * SAFE_DIVIDE(SUM(reached_purchase), COUNT(*)), 1) AS view_to_purchase_pct
FROM session_segments
GROUP BY segment, segment_value
-- Rates from very small groups are mostly noise.
HAVING COUNT(*) >= 100
ORDER BY segment, view_sessions DESC;
