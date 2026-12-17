CREATE SCHEMA IF NOT EXISTS mart;

CREATE OR REPLACE TABLE mart.coupon_effectiveness AS
WITH params AS (
    SELECT 56 AS lookback_days
),
redemptions AS (
    SELECT
        row_number() OVER (ORDER BY campaign_id, household_key, day, coupon_upc) AS redemption_id,
        household_key,
        day,
        coupon_upc,
        campaign_id
    FROM dwh.fct_coupon_redemption
),
redemption_products AS (
    SELECT
        r.redemption_id,
        r.household_key,
        r.day,
        r.campaign_id,
        b.product_id
    FROM redemptions AS r
    JOIN dwh.bridge_coupon_product AS b
      ON b.coupon_upc  = r.coupon_upc
     AND b.campaign_id = r.campaign_id
),
matched_lines AS (
    SELECT
        rp.redemption_id,
        sum(l.sales_value)                                    AS sales_value,
        sum(l.manufacturer_coupon_cost + l.coupon_match_cost) AS coupon_cost,
        sum(l.manufacturer_coupon_cost)                       AS manufacturer_cost,
        sum(l.coupon_match_cost)                              AS retailer_match_cost
    FROM redemption_products AS rp
    JOIN dwh.fct_sales_line AS l
      ON l.household_key = rp.household_key
     AND l.day           = rp.day
     AND l.product_id    = rp.product_id
     AND l.is_coupon_used
    GROUP BY rp.redemption_id
),
history AS (
    SELECT
        r.redemption_id,
        EXISTS (
            SELECT 1
            FROM redemption_products AS rp
            JOIN dwh.fct_sales_line AS l
              ON l.household_key = rp.household_key
             AND l.product_id    = rp.product_id
            CROSS JOIN params AS p
            WHERE rp.redemption_id = r.redemption_id
              AND l.day BETWEEN rp.day - p.lookback_days AND rp.day - 1
        ) AS is_recent_buyer,
        EXISTS (
            SELECT 1
            FROM redemption_products AS rp
            JOIN dwh.fct_sales_line AS l
              ON l.household_key = rp.household_key
             AND l.product_id    = rp.product_id
            WHERE rp.redemption_id = r.redemption_id
              AND l.day < rp.day
        ) AS is_ever_buyer
    FROM redemptions AS r
),
redemption_level AS (
    SELECT
        r.redemption_id,
        r.campaign_id,
        m.redemption_id IS NOT NULL        AS is_matched,
        h.is_recent_buyer,
        h.is_ever_buyer,
        coalesce(m.sales_value, 0)         AS sales_value,
        coalesce(m.coupon_cost, 0)         AS coupon_cost,
        coalesce(m.manufacturer_cost, 0)   AS manufacturer_cost,
        coalesce(m.retailer_match_cost, 0) AS retailer_match_cost
    FROM redemptions AS r
    JOIN history AS h USING (redemption_id)
    LEFT JOIN matched_lines AS m USING (redemption_id)
)
SELECT
    rl.campaign_id,
    c.campaign_type,
    count(*)                                                      AS n_redemptions,
    count(*) FILTER (WHERE rl.is_matched)                         AS n_matched,
    count(*) FILTER (WHERE rl.is_matched) * 1.0 / count(*)        AS share_matched,
    count(*) FILTER (WHERE rl.is_recent_buyer)                    AS n_recent_buyers,
    count(*) FILTER (WHERE rl.is_recent_buyer) * 1.0 / count(*)   AS share_recent_buyers,
    count(*) FILTER (WHERE NOT rl.is_ever_buyer)                  AS n_new_to_product,
    count(*) FILTER (WHERE NOT rl.is_ever_buyer) * 1.0 / count(*) AS share_new_to_product,
    sum(rl.sales_value)                                           AS coupon_sales,
    sum(rl.coupon_cost)                                           AS coupon_cost,
    sum(rl.manufacturer_cost)                                     AS manufacturer_cost,
    sum(rl.retailer_match_cost)                                   AS retailer_match_cost,
    sum(rl.coupon_cost) FILTER (WHERE rl.is_recent_buyer)         AS coupon_cost_recent_buyers,
    sum(rl.coupon_cost) FILTER (WHERE rl.is_recent_buyer)
      / NULLIF(sum(rl.coupon_cost), 0)                            AS share_cost_recent_buyers
FROM redemption_level AS rl
JOIN dwh.dim_campaign AS c USING (campaign_id)
GROUP BY rl.campaign_id, c.campaign_type;