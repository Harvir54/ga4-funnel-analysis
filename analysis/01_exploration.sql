-- 01_exploration.sql
-- First look at the GA4 sample data (Google Merchandise Store).
-- Run in BigQuery. LIMIT does not reduce bytes scanned, so select only needed columns.

-- Q1: What dates does the data cover?
SELECT
  MIN(event_date) AS first_day,
  MAX(event_date) AS last_day
FROM `bigquery-public-data.ga4_obfuscated_sample_ecommerce.events_*`;

-- Q2: How many events and unique users?
SELECT
  COUNT(*) AS total_events,
  COUNT(DISTINCT user_pseudo_id) AS unique_users
FROM `bigquery-public-data.ga4_obfuscated_sample_ecommerce.events_*`;

-- Q3: What are the event types, most common first?
SELECT
  event_name,
  COUNT(*) AS events
FROM `bigquery-public-data.ga4_obfuscated_sample_ecommerce.events_*`
GROUP BY event_name
ORDER BY events DESC;

-- Q4: How many unique users did each funnel step?
-- Rough version: counts anyone who did the step, not whether they did the steps in order.
SELECT
  event_name,
  COUNT(DISTINCT user_pseudo_id) AS users
FROM `bigquery-public-data.ga4_obfuscated_sample_ecommerce.events_*`
WHERE event_name IN ('view_item', 'add_to_cart', 'begin_checkout', 'purchase')
GROUP BY event_name
ORDER BY users DESC;

-- Q5: How many users by device type?
-- A user seen on two device types is counted once in each.
SELECT
  device.category AS device_type,
  COUNT(DISTINCT user_pseudo_id) AS users
FROM `bigquery-public-data.ga4_obfuscated_sample_ecommerce.events_*`
GROUP BY device_type
ORDER BY users DESC;
