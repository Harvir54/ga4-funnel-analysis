-- 08_weekly_trend.sql
-- Is the funnel stable over time, or does one period (such as the holidays) drive it?
-- Same funnel as 02_ordered_funnel.sql (Q4), by week and visitor type. Feeds the dashboard.
-- Weeks start on Monday. The first and last weeks can be partial.

WITH raw_events AS (
  SELECT
    user_pseudo_id,
    (SELECT value.int_value FROM UNNEST(event_params) WHERE key = 'ga_session_id') AS session_id,
    (SELECT value.int_value FROM UNNEST(event_params) WHERE key = 'ga_session_number') AS session_number,
    DATE_TRUNC(PARSE_DATE('%Y%m%d', event_date), WEEK(MONDAY)) AS week_start,
    event_name
  FROM `bigquery-public-data.ga4_obfuscated_sample_ecommerce.events_*`
  WHERE event_name IN ('view_item', 'add_to_cart', 'begin_checkout', 'purchase')
),

sessions AS (
  SELECT
    user_pseudo_id,
    session_id,
    MIN(week_start) AS week_start,
    CASE WHEN MIN(session_number) = 1 THEN 'new' WHEN MIN(session_number) > 1 THEN 'returning' ELSE '(unknown)' END
      AS visitor_type,
    MAX(CASE WHEN event_name IN ('add_to_cart', 'begin_checkout', 'purchase') THEN 1 ELSE 0 END) AS reached_cart,
    MAX(CASE WHEN event_name IN ('begin_checkout', 'purchase') THEN 1 ELSE 0 END) AS reached_checkout,
    MAX(CASE WHEN event_name = 'purchase' THEN 1 ELSE 0 END) AS reached_purchase
  FROM raw_events
  WHERE user_pseudo_id IS NOT NULL
    AND session_id IS NOT NULL
  GROUP BY user_pseudo_id, session_id
  HAVING MAX(CASE WHEN event_name = 'view_item' THEN 1 ELSE 0 END) = 1
)

SELECT
  week_start,
  visitor_type,
  COUNT(*) AS view_sessions,
  SUM(reached_cart) AS cart_sessions,
  SUM(reached_checkout) AS checkout_sessions,
  SUM(reached_purchase) AS purchase_sessions
FROM sessions
GROUP BY week_start, visitor_type
ORDER BY week_start, visitor_type;
