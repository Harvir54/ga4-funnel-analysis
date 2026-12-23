-- 04_checkout_steps.sql
-- Where inside checkout do sessions stop?
-- begin_checkout -> add_shipping_info -> add_payment_info -> purchase
--
-- Starts from every session with a begin_checkout, even if it had no earlier
-- view_item or add_to_cart, so the first number can be higher than in 02.
-- If sessions_any_order is much higher than sessions, checkout events often fire
-- out of order or not at all, and the ordered numbers should not be trusted.

WITH raw_events AS (
  SELECT
    user_pseudo_id,
    (SELECT value.int_value FROM UNNEST(event_params) WHERE key = 'ga_session_id') AS session_id,
    event_name,
    event_timestamp
  FROM `bigquery-public-data.ga4_obfuscated_sample_ecommerce.events_*`
  WHERE event_name IN ('begin_checkout', 'add_shipping_info', 'add_payment_info', 'purchase')
),

with_checkout AS (
  SELECT
    *,
    MIN(CASE WHEN event_name = 'begin_checkout' THEN event_timestamp END)
      OVER (PARTITION BY user_pseudo_id, session_id) AS checkout_time
  FROM raw_events
  WHERE user_pseudo_id IS NOT NULL
    AND session_id IS NOT NULL
),

with_shipping AS (
  SELECT
    *,
    MIN(CASE WHEN event_name = 'add_shipping_info' AND event_timestamp >= checkout_time THEN event_timestamp END)
      OVER (PARTITION BY user_pseudo_id, session_id) AS shipping_time
  FROM with_checkout
),

with_payment AS (
  SELECT
    *,
    MIN(CASE WHEN event_name = 'add_payment_info' AND event_timestamp >= shipping_time THEN event_timestamp END)
      OVER (PARTITION BY user_pseudo_id, session_id) AS payment_time
  FROM with_shipping
),

-- One row per session that began checkout. "has_" ignores order, "reached_" does not.
sessions AS (
  SELECT
    user_pseudo_id,
    session_id,
    MAX(CASE WHEN event_name = 'add_shipping_info' THEN 1 ELSE 0 END) AS has_shipping,
    MAX(CASE WHEN event_name = 'add_payment_info' THEN 1 ELSE 0 END) AS has_payment,
    MAX(CASE WHEN event_name = 'purchase' THEN 1 ELSE 0 END) AS has_purchase,
    MAX(CASE WHEN shipping_time IS NOT NULL THEN 1 ELSE 0 END) AS reached_shipping,
    MAX(CASE WHEN payment_time IS NOT NULL THEN 1 ELSE 0 END) AS reached_payment,
    MAX(CASE WHEN event_name = 'purchase' AND event_timestamp >= payment_time THEN 1 ELSE 0 END)
      AS reached_purchase
  FROM with_payment
  WHERE checkout_time IS NOT NULL
  GROUP BY user_pseudo_id, session_id
),

steps AS (
  SELECT 1 AS step_number, 'begin_checkout' AS step, COUNT(*) AS sessions, COUNT(*) AS sessions_any_order
  FROM sessions
  UNION ALL
  SELECT 2, 'add_shipping_info', SUM(reached_shipping), SUM(has_shipping) FROM sessions
  UNION ALL
  SELECT 3, 'add_payment_info', SUM(reached_payment), SUM(has_payment) FROM sessions
  UNION ALL
  SELECT 4, 'purchase', SUM(reached_purchase), SUM(has_purchase) FROM sessions
)

SELECT
  step_number,
  step,
  sessions,
  sessions_any_order,
  LAG(sessions) OVER (ORDER BY step_number) - sessions AS sessions_lost,
  ROUND(100 * SAFE_DIVIDE(sessions, LAG(sessions) OVER (ORDER BY step_number)), 1)
    AS pct_of_previous_step,
  ROUND(100 * SAFE_DIVIDE(sessions, FIRST_VALUE(sessions) OVER (ORDER BY step_number)), 1)
    AS pct_of_checkouts
FROM steps
ORDER BY step_number;
