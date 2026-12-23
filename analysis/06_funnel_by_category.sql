-- 06_funnel_by_category.sql
-- Do some product categories lose more sessions than others?

-- Q1: How complete is the item data on each event?
-- Q2 needs a category on every step. If one step often has no items or no category,
-- its drop in Q2 is a tracking gap, not shopper behaviour.
SELECT
  event_name,
  COUNT(*) AS events,
  COUNTIF(ARRAY_LENGTH(items) = 0) AS events_without_items,
  ROUND(AVG(ARRAY_LENGTH(items)), 1) AS avg_items_per_event,
  COUNTIF(EXISTS (
    SELECT 1 FROM UNNEST(items) AS item
    WHERE item.item_category IS NULL OR item.item_category IN ('', '(not set)')
  )) AS events_with_uncategorised_items
FROM `bigquery-public-data.ga4_obfuscated_sample_ecommerce.events_*`
WHERE event_name IN ('view_item', 'add_to_cart', 'purchase')
GROUP BY event_name
ORDER BY events DESC;

-- Q2: How far does each category get, in order, within a session?
-- Counts a session once per category, so a session that views two categories is in
-- both rows and the rows do not add up to the totals in 02.
-- begin_checkout is left out because it is about the whole cart, not one category.
WITH raw_events AS (
  SELECT
    user_pseudo_id,
    (SELECT value.int_value FROM UNNEST(event_params) WHERE key = 'ga_session_id') AS session_id,
    event_name,
    event_timestamp,
    item.item_category AS item_category
  FROM `bigquery-public-data.ga4_obfuscated_sample_ecommerce.events_*`,
    UNNEST(items) AS item
  WHERE event_name IN ('view_item', 'add_to_cart', 'purchase')
),

events AS (
  SELECT
    user_pseudo_id,
    session_id,
    event_name,
    event_timestamp,
    COALESCE(NULLIF(item_category, ''), '(not set)') AS category
  FROM raw_events
  WHERE user_pseudo_id IS NOT NULL
    AND session_id IS NOT NULL
),

with_view AS (
  SELECT
    *,
    MIN(CASE WHEN event_name = 'view_item' THEN event_timestamp END)
      OVER (PARTITION BY user_pseudo_id, session_id, category) AS view_time
  FROM events
),

with_cart AS (
  SELECT
    *,
    MIN(CASE WHEN event_name = 'add_to_cart' AND event_timestamp >= view_time THEN event_timestamp END)
      OVER (PARTITION BY user_pseudo_id, session_id, category) AS cart_time
  FROM with_view
),

-- One row per session and category viewed.
session_categories AS (
  SELECT
    user_pseudo_id,
    session_id,
    category,
    MAX(CASE WHEN cart_time IS NOT NULL THEN 1 ELSE 0 END) AS reached_cart,
    MAX(CASE WHEN event_name = 'purchase' AND event_timestamp >= cart_time THEN 1 ELSE 0 END)
      AS reached_purchase
  FROM with_cart
  WHERE view_time IS NOT NULL
  GROUP BY user_pseudo_id, session_id, category
)

SELECT
  category,
  COUNT(*) AS view_sessions,
  SUM(reached_cart) AS cart_sessions,
  SUM(reached_purchase) AS purchase_sessions,
  ROUND(100 * SAFE_DIVIDE(SUM(reached_cart), COUNT(*)), 1) AS view_to_cart_pct,
  ROUND(100 * SAFE_DIVIDE(SUM(reached_purchase), SUM(reached_cart)), 1) AS cart_to_purchase_pct
FROM session_categories
GROUP BY category
-- Rates from very small groups are mostly noise.
HAVING COUNT(*) >= 100
ORDER BY view_sessions DESC;
