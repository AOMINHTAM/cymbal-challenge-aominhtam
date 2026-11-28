-- ============================================================================
-- Task 01: Multi-Source Metrics Reconciliation & Anomaly Audit (GoogleSQL)
-- Project: Cymbal Pets
-- Purpose:
--   1. Reconcile BigQuery (orders, order_items), Cloud SQL (customers via
--      EXTERNAL_QUERY), and GCS promo campaign rules without SELECT * or fan-out.
--   2. Enforce early date/partition pruning and column pruning.
--   3. Compute standardized KPIs: Net Revenue, Overall AOV, Retail AOV, B2B AOV,
--      B2B/B2C Order & Revenue Share, and Promo Rate.
-- Note:
--   Replace `<PROJECT_ID>` (or bind via bq --parameter / sed) before execution.
--   `order_items.price` is already line-item total (unit_price * quantity).
-- ============================================================================

DECLARE analysis_start_date DATE DEFAULT DATE('2024-01-01');
DECLARE analysis_end_date   DATE DEFAULT CURRENT_DATE();

WITH filtered_orders AS (
  -- Early partition/date filter + strict column pruning (no SELECT *)
  SELECT
    SAFE_CAST(o.order_id AS INT64) AS order_id,
    SAFE_CAST(o.customer_id AS INT64) AS customer_id,
    DATE(o.order_date) AS order_date,
    DATE_TRUNC(DATE(o.order_date), MONTH) AS order_month,
    DATE_TRUNC(DATE(o.order_date), WEEK(MONDAY)) AS order_week,
    TRIM(o.order_type) AS order_type,
    NULLIF(UPPER(TRIM(o.promo_code)), '') AS promo_code
  FROM `<PROJECT_ID>.cymbal_pets.orders` AS o
  WHERE DATE(o.order_date) >= analysis_start_date
    AND DATE(o.order_date) <= analysis_end_date
    AND o.order_id IS NOT NULL
),

order_item_totals AS (
  -- Pre-aggregate order_items to order_id grain to eliminate 1:N fan-out
  SELECT
    SAFE_CAST(oi.order_id AS INT64) AS order_id,
    COUNT(oi.order_item_id) AS line_item_count,
    SUM(SAFE_CAST(oi.quantity AS INT64)) AS total_units,
    ROUND(SUM(SAFE_CAST(oi.price AS NUMERIC)), 2) AS net_revenue
  FROM `<PROJECT_ID>.cymbal_pets.order_items` AS oi
  WHERE EXISTS (
    SELECT 1
    FROM filtered_orders AS fo
    WHERE fo.order_id = SAFE_CAST(oi.order_id AS INT64)
  )
  GROUP BY 1
),

cloudsql_customers AS (
  -- Cross-source reconciliation with Cloud SQL Postgres operational DB
  SELECT
    SAFE_CAST(customer_id AS INT64) AS customer_id,
    TRIM(customer_type) AS customer_type,
    DATE(signup_date) AS signup_date,
    CAST(loyalty_member AS BOOL) AS loyalty_member
  FROM EXTERNAL_QUERY(
    '<PROJECT_ID>.us.cymbal-pets-cloudsql',
    '''
    SELECT
      customer_id,
      customer_type,
      signup_date,
      loyalty_member
    FROM customers
    '''
  )
  -- Defensive deduplication on customer_id
  QUALIFY ROW_NUMBER() OVER (PARTITION BY SAFE_CAST(customer_id AS INT64) ORDER BY signup_date DESC) = 1
),

gcs_promo_dedup AS (
  -- Deduplicate GCS promo_events external table by promo_code to prevent 1:N fan-out
  SELECT
    UPPER(TRIM(promo_code)) AS promo_code,
    promo_id,
    campaign_name,
    discount_type,
    SAFE_CAST(discount_value AS NUMERIC) AS discount_value,
    target_segment
  FROM `<PROJECT_ID>.cymbal_pets.promo_events_ext`
  WHERE promo_code IS NOT NULL
  QUALIFY ROW_NUMBER() OVER (
    PARTITION BY UPPER(TRIM(promo_code))
    ORDER BY SAFE.PARSE_DATE('%Y-%m-%d', start_date) DESC, promo_id ASC
  ) = 1
),

reconciled_orders AS (
  -- Guaranteed 1-row-per-order grain
  SELECT
    o.order_id,
    o.customer_id,
    o.order_date,
    o.order_month,
    o.order_week,
    o.order_type,
    o.promo_code,
    (o.promo_code IS NOT NULL) AS has_promo,
    COALESCE(c.customer_type, 'Individual') AS customer_type,
    c.signup_date,
    (
      o.order_type = 'B2B-Wholesale'
      OR COALESCE(c.customer_type, '') = 'Business'
    ) AS is_b2b_order,
    COALESCE(it.net_revenue, NUMERIC '0') AS net_revenue,
    COALESCE(it.total_units, 0) AS total_units,
    p.campaign_name,
    p.discount_type,
    p.discount_value
  FROM filtered_orders AS o
  LEFT JOIN order_item_totals AS it
    ON o.order_id = it.order_id
  LEFT JOIN cloudsql_customers AS c
    ON o.customer_id = c.customer_id
  LEFT JOIN gcs_promo_dedup AS p
    ON o.promo_code = p.promo_code
)

-- Monthly KPI Scorecard & Cross-Source Reconciliation Summary
SELECT
  order_month,
  COUNT(order_id) AS total_orders,
  COUNT(DISTINCT customer_id) AS active_customers,
  ROUND(SUM(net_revenue), 2) AS total_net_revenue,
  ROUND(SAFE_DIVIDE(SUM(net_revenue), COUNT(order_id)), 2) AS overall_aov,
  -- Retail (B2C) KPIs
  COUNTIF(NOT is_b2b_order) AS retail_orders,
  ROUND(SUM(IF(NOT is_b2b_order, net_revenue, NUMERIC '0')), 2) AS retail_net_revenue,
  ROUND(SAFE_DIVIDE(
    SUM(IF(NOT is_b2b_order, net_revenue, NUMERIC '0')),
    COUNTIF(NOT is_b2b_order)
  ), 2) AS retail_aov,
  -- Business (B2B) KPIs
  COUNTIF(is_b2b_order) AS b2b_orders,
  ROUND(SUM(IF(is_b2b_order, net_revenue, NUMERIC '0')), 2) AS b2b_net_revenue,
  ROUND(SAFE_DIVIDE(
    SUM(IF(is_b2b_order, net_revenue, NUMERIC '0')),
    COUNTIF(is_b2b_order)
  ), 2) AS b2b_aov,
  -- Segment Share & Promo Rate
  ROUND(SAFE_DIVIDE(COUNTIF(is_b2b_order), COUNT(order_id)) * 100, 2) AS b2b_order_share_pct,
  ROUND(SAFE_DIVIDE(COUNTIF(NOT is_b2b_order), COUNT(order_id)) * 100, 2) AS b2c_order_share_pct,
  ROUND(SAFE_DIVIDE(
    SUM(IF(is_b2b_order, net_revenue, NUMERIC '0')),
    SUM(net_revenue)
  ) * 100, 2) AS b2b_revenue_share_pct,
  ROUND(SAFE_DIVIDE(COUNTIF(has_promo), COUNT(order_id)) * 100, 2) AS promo_rate_pct
FROM reconciled_orders
GROUP BY order_month
ORDER BY order_month ASC;
