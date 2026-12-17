CREATE SCHEMA IF NOT EXISTS dq;

CREATE OR REPLACE MACRO dq.check_status(actual, expected, severity) AS
    CASE
        WHEN actual IS NULL OR expected IS NULL THEN 'FAIL'
        WHEN actual = expected                  THEN 'PASS'
        WHEN severity = 'warn'                  THEN 'WARN'
        ELSE 'FAIL'
    END;

CREATE OR REPLACE VIEW dq.dwh_checks AS
WITH
stg_sales_metrics AS (
    SELECT
        count(*)                                     AS row_count,
        count(DISTINCT household_key)                AS n_households,
        count(DISTINCT basket_id)                    AS n_baskets,
        min(day)                                     AS min_day,
        max(day)                                     AS max_day,
        sum(quantity)                                AS total_quantity,
        round(sum(sales_value) * 100)                AS sales,
        round(sum(retailer_discount_cost) * 100)     AS retailer_cost,
        round(sum(manufacturer_coupon_cost) * 100)   AS manufacturer_cost,
        round(sum(customer_paid) * 100)              AS customer_paid
    FROM stg.transactions
),

stg_household_metrics AS (
    SELECT
        household_key,
        min(day) AS first_purchase_day,
        max(day) AS last_purchase_day
    FROM stg.transactions
    GROUP BY household_key
),

stg_day_metrics AS (
    SELECT
        day,
        min(week_no)            AS week_no,
        count(DISTINCT week_no) AS n_weeks
    FROM stg.transactions
    GROUP BY day
),

-- ==========================================
-- 1. DIM DAY
-- ==========================================

day_metrics AS (
    SELECT
        count(*)                                     AS row_count,
        count(*) - count(DISTINCT d.day)             AS duplicate_keys,
        count(*) FILTER (
            WHERE d.day IS NULL
               OR d.day NOT BETWEEN (SELECT min_day FROM stg_sales_metrics)
                                AND (SELECT max_day FROM stg_sales_metrics)
        )                                            AS invalid_day,
        count(*) FILTER (
            WHERE d.is_campaign_period IS DISTINCT FROM (d.n_active_campaigns > 0)
        )                                            AS incorrect_campaign_flag,
        count(*) FILTER (
            WHERE d.n_active_campaigns IS DISTINCT FROM (
                SELECT count(*)
                FROM stg.campaigns c
                WHERE d.day BETWEEN c.start_day AND c.end_day
            )
        )                                            AS incorrect_active_campaigns,
        count(*) FILTER (
            WHERE s.day IS NOT NULL
              AND (s.n_weeks <> 1 OR d.week_no IS DISTINCT FROM s.week_no)
        )                                            AS incorrect_week_no
    FROM dwh.dim_day d
    LEFT JOIN stg_day_metrics s USING (day)
),

household_metrics AS (
    SELECT
        count(*)                                     AS row_count,
        count(*) - count(DISTINCT h.household_key)   AS duplicate_keys,
        count(*) FILTER (
            WHERE h.first_purchase_day IS NULL
               OR h.last_purchase_day  IS NULL
               OR h.first_purchase_day > h.last_purchase_day
        )                                            AS invalid_purchase_days,
        count(*) FILTER (
            WHERE h.first_purchase_day IS DISTINCT FROM s.first_purchase_day
        )                                            AS incorrect_first_purchase_day,
        count(*) FILTER (
            WHERE h.last_purchase_day IS DISTINCT FROM s.last_purchase_day
        )                                            AS incorrect_last_purchase_day,
        count(*) FILTER (
            WHERE h.has_demographics IS DISTINCT FROM (
                EXISTS (SELECT 1 FROM stg.households sh WHERE sh.household_key = h.household_key)
            )
        )                                            AS incorrect_demographics_flag,
        count(*) FILTER (
            WHERE h.ever_targeted IS DISTINCT FROM (
                EXISTS (SELECT 1 FROM stg.campaign_households ch WHERE ch.household_key = h.household_key)
            )
        )                                            AS incorrect_targeted_flag,
        count(*) FILTER (
            WHERE h.n_campaigns_received IS DISTINCT FROM (
                SELECT count(DISTINCT campaign_id)
                FROM stg.campaign_households ch
                WHERE ch.household_key = h.household_key
            )
        )                                            AS incorrect_campaign_count,
        count(*) FILTER (WHERE s.household_key IS NULL) AS unexpected_household
    FROM dwh.dim_household h
    LEFT JOIN stg_household_metrics s USING (household_key)
),

product_metrics AS (
    SELECT
        count(*)                                     AS row_count,
        count(*) - count(DISTINCT product_id)        AS duplicate_keys,
        count(*) FILTER (
            WHERE ever_sold IS DISTINCT FROM (
                EXISTS (SELECT 1 FROM stg.transactions t WHERE t.product_id = p.product_id)
            )
        )                                            AS incorrect_ever_sold,
        count(*) FILTER (
            WHERE NOT EXISTS (SELECT 1 FROM stg.products s WHERE s.product_id = p.product_id)
        )                                            AS unexpected_product
    FROM dwh.dim_product p
),
campaign_metrics AS (
    SELECT
        count(*)                                     AS row_count,
        count(*) - count(DISTINCT campaign_id)       AS duplicate_keys,
        count(*) FILTER (
            WHERE start_day IS NULL
               OR end_day IS NULL
               OR duration_days IS NULL
               OR duration_days <= 0
               OR duration_days IS DISTINCT FROM (end_day - start_day + 1)
        )                                            AS incorrect_duration,
        count(*) FILTER (
            WHERE n_households_targeted IS DISTINCT FROM (
                SELECT count(DISTINCT household_key)
                FROM stg.campaign_households ch
                WHERE ch.campaign_id = c.campaign_id
            )
        )                                            AS incorrect_targeted_count,
        count(*) FILTER (
            WHERE n_coupons IS DISTINCT FROM (
                SELECT count(DISTINCT coupon_upc)
                FROM stg.coupons cp
                WHERE cp.campaign_id = c.campaign_id
            )
        )                                            AS incorrect_coupon_count,
        count(*) FILTER (
            WHERE n_redemptions IS DISTINCT FROM (
                SELECT count(*)
                FROM stg.coupon_redemptions cr
                WHERE cr.campaign_id = c.campaign_id
            )
        )                                            AS incorrect_redemption_count,
        count(*) FILTER (
            WHERE NOT EXISTS (
                SELECT 1
                FROM stg.campaigns s
                WHERE s.campaign_id = c.campaign_id
                  AND s.start_day     IS NOT DISTINCT FROM c.start_day
                  AND s.end_day       IS NOT DISTINCT FROM c.end_day
                  AND s.campaign_type IS NOT DISTINCT FROM c.campaign_type
            )
        )                                            AS incorrect_campaign_attributes
    FROM dwh.dim_campaign c
),
sales_metrics AS (
    SELECT
        count(*)                                     AS row_count,
        round(sum(sales_value) * 100)                AS sales,
        sum(quantity)                                AS total_quantity,
        count(DISTINCT basket_id)                    AS n_baskets,
        round(sum(retailer_discount_cost) * 100)     AS retailer_cost,
        round(sum(manufacturer_coupon_cost) * 100)   AS manufacturer_cost,
        round(sum(customer_paid) * 100)              AS customer_paid,
        count(*) FILTER (
            WHERE household_key IS NULL OR product_id IS NULL
               OR basket_id IS NULL     OR day IS NULL
        )                                            AS null_keys,
        count(*) FILTER (
            WHERE round((loyalty_discount_cost + coupon_match_cost) * 100)
                  IS DISTINCT FROM round(retailer_discount_cost * 100)
        )                                            AS cost_identity_broken,
        count(*) FILTER (
            WHERE is_coupon_used IS DISTINCT FROM (manufacturer_coupon_cost > 0)
        )                                            AS incorrect_coupon_flag,
        count(*) FILTER (
            WHERE NOT EXISTS (SELECT 1 FROM dwh.dim_day d WHERE d.day = f.day)
        )                                            AS orphan_day,
        count(*) FILTER (
            WHERE NOT EXISTS (SELECT 1 FROM dwh.dim_product p WHERE p.product_id = f.product_id)
        )                                            AS orphan_product,
        count(*) FILTER (
            WHERE NOT EXISTS (SELECT 1 FROM dwh.dim_household h WHERE h.household_key = f.household_key)
        )                                            AS orphan_household
    FROM dwh.fct_sales_line f
),

-- ==========================================
-- 6. FCT CAMPAIGN TARGET
-- ==========================================

target_metrics AS (
    SELECT
        count(*)                                                 AS row_count,
        count(*) - count(DISTINCT (campaign_id, household_key))  AS duplicate_keys,
        count(*) FILTER (WHERE campaign_id IS NULL OR household_key IS NULL) AS null_keys,
        count(*) FILTER (
            WHERE NOT EXISTS (SELECT 1 FROM dwh.dim_campaign c WHERE c.campaign_id = t.campaign_id)
        )                                                        AS orphan_campaign,
        count(*) FILTER (
            WHERE NOT EXISTS (SELECT 1 FROM dwh.dim_household h WHERE h.household_key = t.household_key)
        )                                                        AS orphan_household
    FROM dwh.fct_campaign_target t
),
redemption_metrics AS (
    SELECT
        count(*)                                     AS row_count,
        count(*) FILTER (
            WHERE household_key IS NULL OR campaign_id IS NULL
               OR coupon_upc IS NULL    OR day IS NULL
        )                                            AS null_keys,
        count(*) FILTER (
            WHERE NOT EXISTS (SELECT 1 FROM dwh.dim_campaign c WHERE c.campaign_id = r.campaign_id)
        )                                            AS orphan_campaign,
        count(*) FILTER (
            WHERE NOT EXISTS (SELECT 1 FROM dwh.dim_household h WHERE h.household_key = r.household_key)
        )                                            AS orphan_household,
        count(*) FILTER (
            WHERE NOT EXISTS (SELECT 1 FROM dwh.dim_day d WHERE d.day = r.day)
        )                                            AS orphan_day
    FROM dwh.fct_coupon_redemption r
),
bridge_metrics AS (
    SELECT
        count(*)                                                          AS row_count,
        count(*) - count(DISTINCT (coupon_upc, product_id, campaign_id))  AS duplicate_keys,
        count(*) FILTER (
            WHERE NOT EXISTS (SELECT 1 FROM dwh.dim_product p WHERE p.product_id = b.product_id)
        )                                                                 AS orphan_product,
        count(*) FILTER (
            WHERE NOT EXISTS (SELECT 1 FROM dwh.dim_campaign c WHERE c.campaign_id = b.campaign_id)
        )                                                                 AS orphan_campaign
    FROM dwh.bridge_coupon_product b
),
stg_sales_rows AS (
    SELECT household_key, basket_id, product_id, day, quantity,
           round(sales_value * 100)              AS sales_value,
           round(retailer_discount_cost * 100)   AS retailer_cost,
           round(manufacturer_coupon_cost * 100) AS manufacturer_cost,
           round(customer_paid * 100)            AS customer_paid
    FROM stg.transactions
),

dwh_sales_rows AS (
    SELECT household_key, basket_id, product_id, day, quantity,
           round(sales_value * 100)              AS sales_value,
           round(retailer_discount_cost * 100)   AS retailer_cost,
           round(manufacturer_coupon_cost * 100) AS manufacturer_cost,
           round(customer_paid * 100)            AS customer_paid
    FROM dwh.fct_sales_line
),

sales_row_checks (table_name, check_name, actual) AS (
    SELECT 'fct_sales_line', 'missing_sales_rows', count(*)
    FROM (SELECT * FROM stg_sales_rows EXCEPT ALL SELECT * FROM dwh_sales_rows)
    UNION ALL
    SELECT 'fct_sales_line', 'unexpected_sales_rows', count(*)
    FROM (SELECT * FROM dwh_sales_rows EXCEPT ALL SELECT * FROM stg_sales_rows)
),
zero_checks (table_name, check_name, actual) AS (
    SELECT 'dim_day', metric, value
    FROM (UNPIVOT (SELECT * EXCLUDE (row_count) FROM day_metrics)
          ON COLUMNS(*) INTO NAME metric VALUE value)
    UNION ALL
    SELECT 'dim_household', metric, value
    FROM (UNPIVOT (SELECT * EXCLUDE (row_count) FROM household_metrics)
          ON COLUMNS(*) INTO NAME metric VALUE value)
    UNION ALL
    SELECT 'dim_product', metric, value
    FROM (UNPIVOT (SELECT * EXCLUDE (row_count) FROM product_metrics)
          ON COLUMNS(*) INTO NAME metric VALUE value)
    UNION ALL
    SELECT 'dim_campaign', metric, value
    FROM (UNPIVOT (SELECT * EXCLUDE (row_count) FROM campaign_metrics)
          ON COLUMNS(*) INTO NAME metric VALUE value)
    UNION ALL
    SELECT 'fct_sales_line', metric, value
    FROM (UNPIVOT (SELECT * EXCLUDE (row_count, sales, total_quantity, n_baskets,
                                                   retailer_cost, manufacturer_cost, customer_paid)
                                 FROM sales_metrics)
          ON COLUMNS(*) INTO NAME metric VALUE value)
    UNION ALL
    SELECT 'fct_campaign_target', metric, value
    FROM (UNPIVOT (SELECT * EXCLUDE (row_count) FROM target_metrics)
          ON COLUMNS(*) INTO NAME metric VALUE value)
    UNION ALL
    SELECT 'fct_coupon_redemption', metric, value
    FROM (UNPIVOT (SELECT * EXCLUDE (row_count) FROM redemption_metrics)
          ON COLUMNS(*) INTO NAME metric VALUE value)
    UNION ALL
    SELECT 'bridge_coupon_product', metric, value
    FROM (UNPIVOT (SELECT * EXCLUDE (row_count) FROM bridge_metrics)
          ON COLUMNS(*) INTO NAME metric VALUE value)
    UNION ALL
    SELECT * FROM sales_row_checks
),
reconciliation (table_name, check_name, actual, expected) AS (
    SELECT 'fct_sales_line', v.*
    FROM sales_metrics f
    CROSS JOIN stg_sales_metrics s
    CROSS JOIN LATERAL (
        VALUES
            ('row_count_vs_stg',         f.row_count,         s.row_count),
            ('sales_vs_stg',             f.sales,             s.sales),
            ('quantity_vs_stg',          f.total_quantity,    s.total_quantity),
            ('baskets_vs_stg',           f.n_baskets,         s.n_baskets),
            ('retailer_cost_vs_stg',     f.retailer_cost,     s.retailer_cost),
            ('manufacturer_cost_vs_stg', f.manufacturer_cost, s.manufacturer_cost),
            ('customer_paid_vs_stg',     f.customer_paid,     s.customer_paid)
    ) AS v (check_name, actual, expected)
    UNION ALL
    SELECT 'dim_day', 'row_count_vs_stg', d.row_count, s.max_day - s.min_day + 1
    FROM day_metrics d, stg_sales_metrics s
    UNION ALL
    SELECT 'dim_household', 'row_count_vs_stg', h.row_count, s.n_households
    FROM household_metrics h, stg_sales_metrics s
    UNION ALL
    SELECT 'dim_product', 'row_count_vs_stg', row_count, (SELECT count(*) FROM stg.products)
    FROM product_metrics
    UNION ALL
    SELECT 'dim_campaign', 'row_count_vs_stg', row_count, (SELECT count(*) FROM stg.campaigns)
    FROM campaign_metrics
    UNION ALL
    SELECT 'fct_campaign_target', 'row_count_vs_stg', row_count, (SELECT count(*) FROM stg.campaign_households)
    FROM target_metrics
    UNION ALL
    SELECT 'fct_coupon_redemption', 'row_count_vs_stg', row_count, (SELECT count(*) FROM stg.coupon_redemptions)
    FROM redemption_metrics
    UNION ALL
    SELECT 'bridge_coupon_product', 'row_count_vs_stg', row_count, (SELECT count(*) FROM stg.coupons)
    FROM bridge_metrics
),

all_checks AS (
    SELECT 'invariants' AS check_type, table_name, check_name, actual, 0 AS expected
    FROM zero_checks
    UNION ALL
    SELECT 'reconciliation', table_name, check_name, actual, expected
    FROM reconciliation
)

SELECT
    'dwh'                                         AS layer,
    check_type,
    table_name,
    check_name,
    actual,
    expected,
    actual - expected                             AS difference,
    'error'                                       AS severity,
    dq.check_status(actual, expected, 'error')    AS status,
    current_timestamp                             AS checked_at
FROM all_checks;