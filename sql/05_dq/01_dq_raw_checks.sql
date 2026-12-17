CREATE SCHEMA IF NOT EXISTS dq;

CREATE OR REPLACE VIEW dq.raw_profile AS

WITH transaction_data AS (
    SELECT
        COUNT(*) AS n_rows,
        COUNT(DISTINCT household_key) AS n_households,
        COUNT(DISTINCT basket_id) AS n_baskets,
        COUNT(DISTINCT product_id) AS n_products,
        COUNT(DISTINCT store_id) AS n_stores,

        MIN(day) AS min_day,
        MAX(day) AS max_day,
        MIN(week_no) AS min_week,
        MAX(week_no) AS max_week,

        SUM(quantity) AS sum_quantity,
        SUM(sales_value) AS sum_sales_value,
        SUM(retail_disc) AS sum_retail_disc,
        SUM(coupon_disc) AS sum_coupon_disc,
        SUM(coupon_match_disc) AS sum_coupon_match_disc,

        COUNT(*) FILTER (
            WHERE household_key IS NULL
               OR basket_id IS NULL
               OR product_id IS NULL
               OR day IS NULL
        ) AS n_null_keys,

        COUNT(*) FILTER (WHERE quantity = 0) AS n_zero_qty,
        COUNT(*) FILTER (WHERE quantity < 0) AS n_negative_qty,
        COUNT(*) FILTER (WHERE sales_value < 0) AS n_negative_sales,
        COUNT(*) FILTER (WHERE retail_disc > 0) AS n_positive_retail_disc,
        COUNT(*) FILTER (WHERE coupon_disc > 0) AS n_positive_coupon_disc,
        COUNT(*) FILTER (WHERE coupon_match_disc > 0) AS n_positive_coupon_match_disc

    FROM raw.transaction_data
),

product AS (
    SELECT
        COUNT(*) AS n_rows,
        COUNT(DISTINCT product_id) AS n_products,
        COUNT(*) - COUNT(product_id) AS n_null_keys,
        COUNT(product_id) - COUNT(DISTINCT product_id) AS n_duplicates
    FROM raw.product
),

hh_demographic AS (
    SELECT
        COUNT(*) AS n_rows,
        COUNT(DISTINCT household_key) AS n_households,
        COUNT(*) - COUNT(household_key) AS n_null_keys,
        COUNT(household_key) - COUNT(DISTINCT household_key) AS n_duplicates
    FROM raw.hh_demographic
),

campaign_desc AS (
    SELECT
        COUNT(*) AS n_rows,
        COUNT(DISTINCT campaign) AS n_campaigns,
        COUNT(*) - COUNT(campaign) AS n_null_keys,
        COUNT(campaign) - COUNT(DISTINCT campaign) AS n_duplicates,

        MIN(start_day) AS min_start_day,
        MAX(end_day) AS max_end_day,

        COUNT(*) FILTER (WHERE description = 'TypeA') AS n_type_a,
        COUNT(*) FILTER (WHERE description = 'TypeB') AS n_type_b,
        COUNT(*) FILTER (WHERE description = 'TypeC') AS n_type_c,
        COUNT(*) FILTER (WHERE start_day > end_day) AS n_invalid_periods

    FROM raw.campaign_desc
),

campaign_table AS (
    SELECT
        COUNT(*) AS n_rows,
        COUNT(DISTINCT household_key) AS n_households,
        COUNT(DISTINCT campaign) AS n_campaigns,
        COUNT(DISTINCT (campaign, household_key)) AS n_unique_pairs,

        COUNT(*) FILTER (
            WHERE campaign IS NULL OR household_key IS NULL
        ) AS n_null_keys

    FROM raw.campaign_table
),

coupon AS (
    SELECT
        COUNT(*) AS n_rows,
        COUNT(DISTINCT coupon_upc) AS n_coupons,
        COUNT(DISTINCT product_id) AS n_products,
        COUNT(DISTINCT campaign) AS n_campaigns,

        COUNT(DISTINCT (
            campaign, coupon_upc, product_id
        )) AS n_unique_combinations,

        COUNT(*) FILTER (
            WHERE campaign IS NULL
               OR coupon_upc IS NULL
               OR product_id IS NULL
        ) AS n_null_keys

    FROM raw.coupon
),

coupon_redempt AS (
    SELECT
        COUNT(*) AS n_rows,
        COUNT(DISTINCT household_key) AS n_households,
        COUNT(DISTINCT coupon_upc) AS n_coupons,
        COUNT(DISTINCT campaign) AS n_campaigns,

        MIN(day) AS min_day,
        MAX(day) AS max_day,

        COUNT(*) FILTER (
            WHERE household_key IS NULL
               OR coupon_upc IS NULL
               OR campaign IS NULL
               OR day IS NULL
        ) AS n_null_keys

    FROM raw.coupon_redempt
)

SELECT 'transaction_data' AS table_name, metric, value
FROM (UNPIVOT transaction_data ON COLUMNS(*) INTO NAME metric VALUE value)

UNION ALL
SELECT 'product', metric, value
FROM (UNPIVOT product ON COLUMNS(*) INTO NAME metric VALUE value)

UNION ALL
SELECT 'hh_demographic', metric, value
FROM (UNPIVOT hh_demographic ON COLUMNS(*) INTO NAME metric VALUE value)

UNION ALL
SELECT 'campaign_desc', metric, value
FROM (UNPIVOT campaign_desc ON COLUMNS(*) INTO NAME metric VALUE value)

UNION ALL
SELECT 'campaign_table', metric, value
FROM (UNPIVOT campaign_table ON COLUMNS(*) INTO NAME metric VALUE value)

UNION ALL
SELECT 'coupon', metric, value
FROM (UNPIVOT coupon ON COLUMNS(*) INTO NAME metric VALUE value)

UNION ALL
SELECT 'coupon_redempt', metric, value
FROM (UNPIVOT coupon_redempt ON COLUMNS(*) INTO NAME metric VALUE value);