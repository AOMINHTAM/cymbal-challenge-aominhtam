{{
    config(
        materialized = "table"
    )
}}

-- Daily time spine required by dbt Semantic Layer / MetricFlow
WITH days AS (
    {{
        dbt_utils.date_spine(
            datepart = "day",
            start_date = "cast('2023-01-01' as date)",
            end_date = "cast('2027-12-31' as date)"
        )
    }}
)

SELECT
    CAST(date_day AS DATE) AS date_day
FROM days
