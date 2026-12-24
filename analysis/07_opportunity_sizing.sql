-- 07_opportunity_sizing.sql
-- Which group, at which step, costs the store the most purchases?
-- 03 shows each group's rates. This ranks the gaps by size, because a small gap in a
-- big group can cost more than a big gap in a small one.
--
-- For each group and step:
--   gap_pts:         the group's rate minus everyone else's, in percentage points
--   z_score:         how unlikely the gap is to be chance. Treat under 3 (either sign) as
--                    noise. It is somewhat overstated, as one user can have many sessions.
--   extra_purchases: estimated purchases gained if the group matched everyone else at
--                    this step and kept its own rates for the later steps
--
-- Do not add extra_purchases across rows: the same session is in all three segments.
-- It is an upper-end estimate of what a fix could win, not a forecast. The gap may come
-- from who is in the group, not from anything the store can change.

-- Starts on 26 November 2020, when add_to_cart tracking became steady (see 02 Q3).
WITH raw_events AS (
  SELECT
    user_pseudo_id,
    (SELECT value.int_value FROM UNNEST(event_params) WHERE key = 'ga_session_id') AS session_id,
    (SELECT value.int_value FROM UNNEST(event_params) WHERE key = 'ga_session_number') AS session_number,
    event_name,
    device.category AS device_category,
    traffic_source.medium AS first_medium
  FROM `bigquery-public-data.ga4_obfuscated_sample_ecommerce.events_*`
  WHERE _TABLE_SUFFIX BETWEEN '20201126' AND '20210131'
    AND event_name IN ('view_item', 'add_to_cart', 'begin_checkout', 'purchase')
),

-- One row per session that viewed an item. Each step means "this step or a later one",
-- as in 02 Q4. MIN picks one value in case a session has more than one.
sessions AS (
  SELECT
    user_pseudo_id,
    session_id,
    MIN(device_category) AS device_category,
    MIN(first_medium) AS first_medium,
    MIN(session_number) AS session_number,
    MAX(CASE WHEN event_name IN ('add_to_cart', 'begin_checkout', 'purchase') THEN 1 ELSE 0 END) AS reached_cart,
    MAX(CASE WHEN event_name IN ('begin_checkout', 'purchase') THEN 1 ELSE 0 END) AS reached_checkout,
    MAX(CASE WHEN event_name = 'purchase' THEN 1 ELSE 0 END) AS reached_purchase
  FROM raw_events
  WHERE user_pseudo_id IS NOT NULL
    AND session_id IS NOT NULL
  GROUP BY user_pseudo_id, session_id
  HAVING MAX(CASE WHEN event_name = 'view_item' THEN 1 ELSE 0 END) = 1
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
),

-- One row per group per step: how many sessions started the step and how many moved on.
transitions AS (
  SELECT segment, segment_value, 1 AS step_number, 'view_to_cart' AS transition,
    COUNT(*) AS entered, SUM(reached_cart) AS advanced, SUM(reached_purchase) AS purchases
  FROM session_segments
  GROUP BY segment, segment_value
  UNION ALL
  SELECT segment, segment_value, 2, 'cart_to_checkout',
    SUM(reached_cart), SUM(reached_checkout), SUM(reached_purchase)
  FROM session_segments
  GROUP BY segment, segment_value
  UNION ALL
  SELECT segment, segment_value, 3, 'checkout_to_purchase',
    SUM(reached_checkout), SUM(reached_purchase), SUM(reached_purchase)
  FROM session_segments
  GROUP BY segment, segment_value
),

-- "Everyone else" is the segment's total minus the group itself.
with_rest AS (
  SELECT
    *,
    SUM(entered) OVER (PARTITION BY segment, step_number) AS all_entered,
    SUM(advanced) OVER (PARTITION BY segment, step_number) AS all_advanced,
    SUM(entered) OVER (PARTITION BY segment, step_number) - entered AS rest_entered,
    SUM(advanced) OVER (PARTITION BY segment, step_number) - advanced AS rest_advanced
  FROM transitions
),

rates AS (
  SELECT
    *,
    SAFE_DIVIDE(advanced, entered) AS rate,
    SAFE_DIVIDE(rest_advanced, rest_entered) AS rest_rate,
    SAFE_DIVIDE(all_advanced, all_entered) AS all_rate,
    -- Share of this group's sessions that went on to buy after passing this step.
    SAFE_DIVIDE(purchases, advanced) AS later_rate
  FROM with_rest
),

-- Two-proportion z-test: the gap divided by its standard error.
scored AS (
  SELECT
    *,
    SAFE_DIVIDE(
      rate - rest_rate,
      SQRT(all_rate * (1 - all_rate) * (SAFE_DIVIDE(1, entered) + SAFE_DIVIDE(1, rest_entered)))
    ) AS z_score,
    CASE WHEN rate < rest_rate THEN (rest_rate - rate) * entered * later_rate ELSE 0 END
      AS extra_purchases
  FROM rates
  -- Rates from very small groups are mostly noise.
  WHERE entered >= 100
    AND rest_entered >= 100
)

SELECT
  segment,
  segment_value,
  transition,
  entered,
  advanced,
  ROUND(100 * rate, 1) AS rate_pct,
  ROUND(100 * rest_rate, 1) AS everyone_else_pct,
  ROUND(100 * (rate - rest_rate), 1) AS gap_pts,
  ROUND(z_score, 1) AS z_score,
  ROUND(extra_purchases, 0) AS extra_purchases,
  RANK() OVER (ORDER BY extra_purchases DESC) AS opportunity_rank
FROM scored
ORDER BY opportunity_rank, segment, segment_value, step_number;
