-- ============================================================================
-- Task 04: 30-Day AOV Scenario Forecasting with Native BigQuery AI.FORECAST
-- Project: Cymbal Pets
-- Purpose:
--   Project 30-day daily AOV with 95% confidence intervals (lower/upper bounds)
--   from semantic mart `fct_customer_orders` across two operational scenarios:
--     1. Baseline (keep_current_voucher): maintain current B2B promo rules.
--     2. Intervention (min_order_150_b2b): enforce $150 min order threshold on
--        B2B promo orders, consolidating split small-ticket B2B orders while
--        preserving B2C retail trajectory.
-- Note:
--   - Uses native BigQuery AI.FORECAST (zero external Python offloading).
--   - Outputs forecast_value, prediction_interval_lower_bound, and
--     prediction_interval_upper_bound at 95% confidence level.
-- ============================================================================

WITH daily_history AS (
  -- Column pruning + partition-friendly aggregation from dbt mart
  SELECT
    order_date,
    is_b2b_order,
    net_revenue,
    order_id,
    customer_id,
    has_promo
  FROM `<PROJECT_ID>.cymbal_pets_mart.fct_customer_orders`
  WHERE order_date IS NOT NULL
),

scenario_series AS (
  -- Scenario 1: Baseline (Observed daily overall AOV trajectory)
  SELECT
    '1_baseline_keep_voucher' AS scenario,
    TIMESTAMP(order_date) AS ts_date,
    ROUND(SAFE_DIVIDE(SUM(net_revenue), COUNT(order_id)), 2) AS daily_aov
  FROM daily_history
  GROUP BY order_date

  UNION ALL

  -- Scenario 2: Policy Intervention (B2B promo requires Min Order >= $150)
  -- Models consolidation of split B2B promo orders into compliant >= $150
  -- baskets per customer-day while keeping total customer spend intact.
  SELECT
    '2_intervention_b2b_min_150' AS scenario,
    TIMESTAMP(order_date) AS ts_date,
    ROUND(SAFE_DIVIDE(
      SUM(net_revenue),
      COUNT(DISTINCT CASE
        WHEN is_b2b_order AND has_promo AND net_revenue < NUMERIC '150'
          THEN CONCAT('CONSOLIDATED_', CAST(customer_id AS STRING), '_', CAST(order_date AS STRING))
        ELSE CAST(order_id AS STRING)
      END)
    ), 2) AS daily_aov
  FROM daily_history
  GROUP BY order_date
),

forecast_output AS (
  SELECT
    scenario,
    DATE(forecast_timestamp) AS forecast_date,
    ROUND(forecast_value, 2) AS forecast_aov,
    ROUND(prediction_interval_lower_bound, 2) AS ci_95_lower_bound,
    ROUND(prediction_interval_upper_bound, 2) AS ci_95_upper_bound,
    confidence_level,
    ai_forecast_status
  FROM AI.FORECAST(
    (
      SELECT
        scenario,
        ts_date,
        CAST(daily_aov AS FLOAT64) AS daily_aov
      FROM scenario_series
      WHERE daily_aov IS NOT NULL
    ),
    data_col => 'daily_aov',
    timestamp_col => 'ts_date',
    id_cols => ['scenario'],
    horizon => 30,
    confidence_level => 0.95
  )
)

SELECT
  scenario,
  forecast_date,
  forecast_aov,
  ci_95_lower_bound,
  ci_95_upper_bound,
  confidence_level,
  ai_forecast_status
FROM forecast_output
ORDER BY scenario ASC, forecast_date ASC;
