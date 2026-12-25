CREATE SCHEMA IF NOT EXISTS mart;

CREATE OR REPLACE TABLE mart.coupon_effectiveness AS

WITH params AS (
    SELECT 56 AS lookback_days
),
redemptions AS (
    SELECT
        ROW_NUMBER() OVER (
            ORDER BY campaign_id, household_key, day, coupon_upc
        ) AS redemption_id,
        household_key,
        day,
        coupon_upc,
        campaign_id
    FROM dwh.fct_coupon_redemption
),
redemption_products AS (
    SELECT DISTINCT
        r.redemption_id,
        r.household_key,
        r.day,
        r.campaign_id,
        b.product_id
    FROM redemptions AS r
    JOIN dwh.bridge_coupon_product AS b
        ON b.coupon_upc = r.coupon_upc
        AND b.campaign_id = r.campaign_id
),
matched_lines AS (
    SELECT
        rp.redemption_id,
        SUM(l.sales_value) AS sales_value,
        SUM(l.manufacturer_coupon_cost)
            AS manufacturer_cost,
        SUM(l.coupon_match_cost)
            AS retailer_match_cost
    FROM redemption_products AS rp
    JOIN dwh.fct_sales_line AS l
        ON l.household_key = rp.household_key
        AND l.day = rp.day
        AND l.product_id = rp.product_id
        AND l.is_coupon_used
    GROUP BY rp.redemption_id
),
history AS (
    SELECT
        rp.redemption_id,
        COUNT(l.product_id) FILTER (
            WHERE l.day >= rp.day - p.lookback_days
        ) > 0 AS is_recent_buyer,
        COUNT(l.product_id) > 0 AS is_ever_buyer
    FROM redemption_products AS rp

    CROSS JOIN params AS p

    LEFT JOIN dwh.fct_sales_line AS l
        ON l.household_key = rp.household_key
        AND l.product_id = rp.product_id
        AND l.day < rp.day

    GROUP BY rp.redemption_id
),
redemption_level AS (
    SELECT
        r.redemption_id,
        r.campaign_id,
        m.redemption_id IS NOT NULL AS is_matched,
        h.is_recent_buyer,
        h.is_ever_buyer,
        m.sales_value,
        m.manufacturer_cost,
        m.retailer_match_cost,
        m.manufacturer_cost + m.retailer_match_cost
            AS coupon_cost
    FROM redemptions AS r
    LEFT JOIN history AS h USING (redemption_id)
    LEFT JOIN matched_lines AS m USING (redemption_id)
)

SELECT
    rl.campaign_id,
    c.campaign_type,
    COUNT(*) AS n_redemptions,
    COUNT(*) FILTER (WHERE rl.is_matched) AS n_matched,
    COUNT(*) FILTER (WHERE rl.is_recent_buyer) AS n_recent_buyers,
    COUNT(*) FILTER (WHERE NOT rl.is_ever_buyer)   AS n_new_to_product,
    COALESCE(SUM(rl.sales_value), 0) AS coupon_sales,
    COALESCE(SUM(rl.coupon_cost), 0) AS coupon_cost,
    COALESCE(SUM(rl.manufacturer_cost), 0) AS manufacturer_cost,
    COALESCE(SUM(rl.retailer_match_cost), 0) AS retailer_match_cost,
    COALESCE(SUM(rl.coupon_cost) FILTER (WHERE rl.is_recent_buyer), 0) AS coupon_cost_recent_buyers
FROM redemption_level AS rl
JOIN dwh.dim_campaign AS c USING (campaign_id)
GROUP BY rl.campaign_id, c.campaign_type;