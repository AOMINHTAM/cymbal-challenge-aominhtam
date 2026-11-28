{{
    config(
        materialized = "view"
    )
}}

-- Staging model for orders:
-- 1. Column pruning & early date filter (no SELECT *)
-- 2. Pre-aggregates order_items at order_id grain to avoid 1:N fan-out
-- 3. Reconciles B2B classification via order_type and Cloud SQL customer_type (is_b2b_order)

WITH filtered_orders AS (
    SELECT
        SAFE_CAST(order_id AS INT64) AS order_id,
        SAFE_CAST(customer_id AS INT64) AS customer_id,
        SAFE_CAST(order_date AS DATE) AS order_date,
        COALESCE(NULLIF(TRIM(order_type), ''), 'Unknown') AS order_type,
        COALESCE(NULLIF(TRIM(payment_method), ''), 'Unknown') AS payment_method,
        NULLIF(TRIM(shipping_address_city), '') AS shipping_address_city,
        SAFE_CAST(store_id AS INT64) AS store_id,
        NULLIF(UPPER(TRIM(promo_code)), '') AS promo_code
    FROM {{ source('cymbal_pets', 'orders') }}
    WHERE order_id IS NOT NULL
      AND SAFE_CAST(order_date AS DATE) >= DATE('{{ var("analysis_start_date") }}')
),

order_items_agg AS (
    -- Note: order_items.price is already line-item total (unit_price * quantity)
    SELECT
        SAFE_CAST(oi.order_id AS INT64) AS order_id,
        COUNT(oi.order_item_id) AS line_item_count,
        SUM(COALESCE(SAFE_CAST(oi.quantity AS INT64), 0)) AS total_units,
        ROUND(SUM(COALESCE(SAFE_CAST(oi.price AS NUMERIC), NUMERIC '0')), 2) AS net_revenue
    FROM {{ source('cymbal_pets', 'order_items') }} AS oi
    WHERE EXISTS (
        SELECT 1
        FROM filtered_orders AS fo
        WHERE fo.order_id = SAFE_CAST(oi.order_id AS INT64)
    )
    GROUP BY 1
),

customers_ref AS (
    SELECT
        customer_id,
        customer_type,
        signup_date,
        loyalty_member
    FROM {{ ref('stg_customers') }}
)

SELECT
    o.order_id,
    o.customer_id,
    (o.customer_id IS NULL) AS is_guest_order,
    o.order_date,
    o.order_type,
    o.payment_method,
    o.shipping_address_city,
    o.store_id,
    o.promo_code,
    (o.promo_code IS NOT NULL) AS has_promo,
    COALESCE(c.customer_type, 'Individual') AS customer_type,
    c.signup_date AS customer_signup_date,
    COALESCE(c.loyalty_member, FALSE) AS loyalty_member,
    (
        o.order_type = 'B2B-Wholesale'
        OR COALESCE(c.customer_type, '') = 'Business'
    ) AS is_b2b_order,
    CASE
        WHEN o.order_type = 'B2B-Wholesale' OR COALESCE(c.customer_type, '') = 'Business'
            THEN 'B2B'
        ELSE 'B2C'
    END AS customer_segment,
    COALESCE(oi.line_item_count, 0) AS line_item_count,
    COALESCE(oi.total_units, 0) AS total_units,
    COALESCE(oi.net_revenue, NUMERIC '0') AS net_revenue
FROM filtered_orders AS o
LEFT JOIN order_items_agg AS oi
    ON o.order_id = oi.order_id
LEFT JOIN customers_ref AS c
    ON o.customer_id = c.customer_id
