{{
    config(
        materialized = "incremental",
        unique_key = "order_id",
        incremental_strategy = "merge",
        partition_by = {
            "field": "order_date",
            "data_type": "date",
            "granularity": "day"
        },
        cluster_by = ["is_b2b_order", "customer_id"],
        on_schema_change = "sync_all_columns"
    )
}}

-- Core Semantic Mart: 1-row-per-order grain (enforced against 1:N promo_events fan-out)
WITH stg_orders AS (
    SELECT
        order_id,
        customer_id,
        is_guest_order,
        order_date,
        order_type,
        payment_method,
        shipping_address_city,
        store_id,
        promo_code,
        has_promo,
        customer_type,
        customer_signup_date,
        loyalty_member,
        is_b2b_order,
        customer_segment,
        line_item_count,
        total_units,
        net_revenue
    FROM {{ ref('stg_orders') }}
    WHERE order_date IS NOT NULL
    {% if is_incremental() %}
      AND order_date >= (
          SELECT DATE_SUB(MAX(order_date), INTERVAL 3 DAY)
          FROM {{ this }}
      )
    {% endif %}
),

promo_events_dedup AS (
    -- Anti-fan-out guard: deduplicate 1:N promotional campaign metadata to 1 row per promo_code
    SELECT
        UPPER(TRIM(promo_code)) AS promo_code,
        TRIM(promo_id) AS promo_id,
        TRIM(campaign_name) AS campaign_name,
        LOWER(TRIM(discount_type)) AS discount_type,
        SAFE_CAST(discount_value AS NUMERIC) AS discount_value,
        SAFE.PARSE_DATE('%Y-%m-%d', TRIM(start_date)) AS promo_start_date,
        SAFE.PARSE_DATE('%Y-%m-%d', TRIM(end_date)) AS promo_end_date,
        TRIM(target_segment) AS promo_target_segment,
        SAFE_CAST(min_order_quantity AS INT64) AS promo_min_order_quantity,
        LOWER(TRIM(status)) AS promo_status
    FROM {{ source('cymbal_pets', 'promo_events_ext') }}
    WHERE promo_code IS NOT NULL
    QUALIFY ROW_NUMBER() OVER (
        PARTITION BY UPPER(TRIM(promo_code))
        ORDER BY SAFE.PARSE_DATE('%Y-%m-%d', TRIM(start_date)) DESC, TRIM(promo_id) ASC
    ) = 1
)

SELECT
    o.order_id,
    o.customer_id,
    o.is_guest_order,
    o.order_date,
    o.order_type,
    o.payment_method,
    o.shipping_address_city,
    o.store_id,
    o.promo_code,
    o.has_promo,
    o.customer_type,
    o.customer_signup_date,
    o.loyalty_member,
    o.is_b2b_order,
    o.customer_segment,
    o.line_item_count,
    o.total_units,
    o.net_revenue,
    p.promo_id,
    p.campaign_name,
    p.discount_type,
    p.discount_value,
    p.promo_start_date,
    p.promo_end_date,
    p.promo_target_segment,
    p.promo_min_order_quantity,
    p.promo_status
FROM stg_orders AS o
LEFT JOIN promo_events_dedup AS p
    ON o.promo_code = p.promo_code
QUALIFY ROW_NUMBER() OVER (
    PARTITION BY o.order_id
    ORDER BY o.order_date DESC
) = 1
