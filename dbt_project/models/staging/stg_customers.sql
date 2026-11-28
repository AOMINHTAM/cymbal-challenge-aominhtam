{{
    config(
        materialized = "view"
    )
}}

-- Staging model for Cloud SQL Postgres operational customers table via BigQuery Federated Connection
SELECT
    SAFE_CAST(customer_id AS INT64) AS customer_id,
    TRIM(first_name) AS first_name,
    TRIM(last_name) AS last_name,
    LOWER(TRIM(email)) AS email,
    COALESCE(NULLIF(TRIM(customer_type), ''), 'Individual') AS customer_type,
    SAFE_CAST(signup_date AS DATE) AS signup_date,
    COALESCE(SAFE_CAST(loyalty_member AS BOOL), FALSE) AS loyalty_member,
    TRIM(address_city) AS address_city,
    TRIM(address_state) AS address_state
FROM EXTERNAL_QUERY(
    '{{ var("cloudsql_connection") }}',
    '''
    SELECT
        customer_id,
        first_name,
        last_name,
        email,
        customer_type,
        signup_date,
        loyalty_member,
        address_city,
        address_state
    FROM customers
    '''
)
WHERE customer_id IS NOT NULL
QUALIFY ROW_NUMBER() OVER (
    PARTITION BY SAFE_CAST(customer_id AS INT64)
    ORDER BY SAFE_CAST(signup_date AS DATE) DESC
) = 1
