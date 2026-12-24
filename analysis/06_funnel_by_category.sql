-- 06_funnel_by_category.sql
-- Do some product categories lose more sessions than others?
--
-- Result: the data cannot answer this, so nothing from Q2 is used in the findings.
--   - 37% of view_item events have no items at all.
--   - Purchases use different labels from views. "Home/Sale/", for example, has thousands
--     of view sessions and no purchases.
--   - add_to_cart events carry 11 items on average, so they may list items shown on the
--     page rather than only the one added.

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

-- Q2: How far does each category get within a session?
-- "Cart" means carted or bought, because some purchases have no add_to_cart recorded.
-- Counts a session once per category, so a session that views two categories is in
-- both rows and the rows do not add up to the totals in 02.
-- begin_checkout is left out because it is about the whole cart, not one category.
-- Starts on 26 November 2020, when add_to_cart tracking became steady (see 02 Q3).
WITH raw_events AS (
  SELECT
    user_pseudo_id,
    (SELECT value.int_value FROM UNNEST(event_params) WHERE key = 'ga_session_id') AS session_id,
    event_name,
    item.item_category AS item_category
  FROM `bigquery-public-data.ga4_obfuscated_sample_ecommerce.events_*`,
    UNNEST(items) AS item
  WHERE _TABLE_SUFFIX BETWEEN '20201126' AND '20210131'
    AND event_name IN ('view_item', 'add_to_cart', 'purchase')
),

-- One row per session and category viewed.
session_categories AS (
  SELECT
    user_pseudo_id,
    session_id,
    COALESCE(NULLIF(item_category, ''), '(not set)') AS category,
    MAX(CASE WHEN event_name IN ('add_to_cart', 'purchase') THEN 1 ELSE 0 END) AS reached_cart,
    MAX(CASE WHEN event_name = 'purchase' THEN 1 ELSE 0 END) AS reached_purchase
  FROM raw_events
  WHERE user_pseudo_id IS NOT NULL
    AND session_id IS NOT NULL
  GROUP BY user_pseudo_id, session_id, category
  HAVING MAX(CASE WHEN event_name = 'view_item' THEN 1 ELSE 0 END) = 1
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
