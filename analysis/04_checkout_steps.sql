-- 04_checkout_steps.sql
-- Where inside checkout do sessions stop?
-- begin_checkout -> add_payment_info -> purchase
--
-- Each step means "this step or a later one". Starts from every session with a
-- begin_checkout, even without a view_item, so the first number is higher than in 02.
--
-- add_shipping_info is only reported as a check. It fires in almost every checkout
-- session, often stamped before begin_checkout, so it does not show who got past shipping.

-- Q1: All checkout sessions.
-- Starts on 26 November 2020, when add_to_cart tracking became steady (see 02 Q3).
WITH raw_events AS (
  SELECT
    user_pseudo_id,
    (SELECT value.int_value FROM UNNEST(event_params) WHERE key = 'ga_session_id') AS session_id,
    event_name
  FROM `bigquery-public-data.ga4_obfuscated_sample_ecommerce.events_*`
  WHERE _TABLE_SUFFIX BETWEEN '20201126' AND '20210131'
    AND event_name IN ('begin_checkout', 'add_shipping_info', 'add_payment_info', 'purchase')
),

sessions AS (
  SELECT
    user_pseudo_id,
    session_id,
    MAX(CASE WHEN event_name = 'add_shipping_info' THEN 1 ELSE 0 END) AS has_shipping_event,
    MAX(CASE WHEN event_name IN ('add_payment_info', 'purchase') THEN 1 ELSE 0 END) AS reached_payment,
    MAX(CASE WHEN event_name = 'purchase' THEN 1 ELSE 0 END) AS reached_purchase
  FROM raw_events
  WHERE user_pseudo_id IS NOT NULL
    AND session_id IS NOT NULL
  GROUP BY user_pseudo_id, session_id
  HAVING MAX(CASE WHEN event_name = 'begin_checkout' THEN 1 ELSE 0 END) = 1
)

SELECT
  COUNT(*) AS checkout_sessions,
  SUM(has_shipping_event) AS sessions_with_shipping_event,
  SUM(reached_payment) AS payment_sessions,
  SUM(reached_purchase) AS purchase_sessions,
  ROUND(100 * SAFE_DIVIDE(SUM(reached_payment), COUNT(*)), 1) AS checkout_to_payment_pct,
  ROUND(100 * SAFE_DIVIDE(SUM(reached_purchase), SUM(reached_payment)), 1) AS payment_to_purchase_pct
FROM sessions;

-- Q2: Do new visitors stop at a different point in checkout than returning ones?
WITH raw_events AS (
  SELECT
    user_pseudo_id,
    (SELECT value.int_value FROM UNNEST(event_params) WHERE key = 'ga_session_id') AS session_id,
    (SELECT value.int_value FROM UNNEST(event_params) WHERE key = 'ga_session_number') AS session_number,
    event_name
  FROM `bigquery-public-data.ga4_obfuscated_sample_ecommerce.events_*`
  WHERE _TABLE_SUFFIX BETWEEN '20201126' AND '20210131'
    AND event_name IN ('begin_checkout', 'add_shipping_info', 'add_payment_info', 'purchase')
),

sessions AS (
  SELECT
    user_pseudo_id,
    session_id,
    CASE WHEN MIN(session_number) = 1 THEN 'new' WHEN MIN(session_number) > 1 THEN 'returning' ELSE '(unknown)' END
      AS visitor_type,
    MAX(CASE WHEN event_name IN ('add_payment_info', 'purchase') THEN 1 ELSE 0 END) AS reached_payment,
    MAX(CASE WHEN event_name = 'purchase' THEN 1 ELSE 0 END) AS reached_purchase
  FROM raw_events
  WHERE user_pseudo_id IS NOT NULL
    AND session_id IS NOT NULL
  GROUP BY user_pseudo_id, session_id
  HAVING MAX(CASE WHEN event_name = 'begin_checkout' THEN 1 ELSE 0 END) = 1
)

SELECT
  visitor_type,
  COUNT(*) AS checkout_sessions,
  SUM(reached_payment) AS payment_sessions,
  SUM(reached_purchase) AS purchase_sessions,
  ROUND(100 * SAFE_DIVIDE(SUM(reached_payment), COUNT(*)), 1) AS checkout_to_payment_pct,
  ROUND(100 * SAFE_DIVIDE(SUM(reached_purchase), SUM(reached_payment)), 1) AS payment_to_purchase_pct
FROM sessions
GROUP BY visitor_type
ORDER BY checkout_sessions DESC;
