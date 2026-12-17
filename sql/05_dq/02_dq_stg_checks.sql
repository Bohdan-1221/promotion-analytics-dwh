CREATE SCHEMA IF NOT EXISTS dq;

CREATE OR REPLACE VIEW dq.stg_checks AS
WITH

-- 1. Полнота: строки не потерялись при очистке
completeness (table_name, check_name, actual, expected, severity) AS (
    SELECT 'transactions',        'row_count_vs_raw',      count(*), dq.raw_metric('transaction_data', 'row_count'),     'error' FROM stg.transactions
    UNION ALL
    SELECT 'products',            'row_count_vs_raw',      count(*), dq.raw_metric('product',          'row_count'),     'error' FROM stg.products
    UNION ALL
    SELECT 'households',          'row_count_vs_raw',      count(*), dq.raw_metric('hh_demographic',   'row_count'),     'error' FROM stg.households
    UNION ALL
    SELECT 'campaigns',           'row_count_vs_raw',      count(*), dq.raw_metric('campaign_desc',    'row_count'),     'error' FROM stg.campaigns
    UNION ALL
    SELECT 'campaign_households', 'row_count_vs_raw',      count(*), dq.raw_metric('campaign_table',   'row_count'),     'error' FROM stg.campaign_households
    UNION ALL
    SELECT 'coupons',             'row_count_vs_raw_dist', count(*), dq.raw_metric('coupon',           'distinct_rows'), 'error' FROM stg.coupons
    UNION ALL
    SELECT 'coupon_redemptions',  'row_count_vs_raw',      count(*), dq.raw_metric('coupon_redempt',   'row_count'),     'error' FROM stg.coupon_redemptions
),

-- 2. Уникальность ключей
uniqueness (table_name, check_name, actual, expected, severity) AS (
    SELECT 'products',            'unique_product_id',    count(*) - count(DISTINCT product_id),                            0, 'error' FROM stg.products
    UNION ALL
    SELECT 'households',          'unique_household_key', count(*) - count(DISTINCT household_key),                         0, 'error' FROM stg.households
    UNION ALL
    SELECT 'campaigns',           'unique_campaign_id',   count(*) - count(DISTINCT campaign_id),                           0, 'error' FROM stg.campaigns
    UNION ALL
    SELECT 'campaign_households', 'unique_hh_campaign',   count(*) - count(DISTINCT (household_key, campaign_id)),          0, 'error' FROM stg.campaign_households
    UNION ALL
    SELECT 'coupons',             'unique_coupon_row',    count(*) - count(DISTINCT (coupon_upc, product_id, campaign_id)), 0, 'error' FROM stg.coupons
),

-- 3. Сверка денег с raw (в центах)
reconciliation (table_name, check_name, actual, expected, severity) AS (
    SELECT 'transactions', 'sales_value_vs_raw',
           round(sum(sales_value) * 100),
           round(dq.raw_metric('transaction_data', 'sum_sales_value') * 100),
           'error'
    FROM stg.transactions
    UNION ALL
    SELECT 'transactions', 'retailer_cost_vs_raw',
           round(sum(retailer_discount_cost) * 100),
           round(-(dq.raw_metric('transaction_data', 'sum_retail_disc')
                 + dq.raw_metric('transaction_data', 'sum_coupon_match_disc')) * 100),
           'error'
    FROM stg.transactions
    UNION ALL
    SELECT 'transactions', 'manufacturer_cost_vs_raw',
           round(sum(manufacturer_coupon_cost) * 100),
           round(-dq.raw_metric('transaction_data', 'sum_coupon_disc') * 100),
           'error'
    FROM stg.transactions
    UNION ALL
    SELECT 'transactions', 'customer_paid_vs_raw',
           round(sum(customer_paid) * 100),
           round((dq.raw_metric('transaction_data', 'sum_sales_value')
                + dq.raw_metric('transaction_data', 'sum_coupon_disc')) * 100),
           'error'
    FROM stg.transactions
),

-- 4. Флаги: стоят в нужном количестве и на нужных строках
flags (table_name, check_name, actual, expected, severity) AS (
    SELECT 'transactions', 'flag_zero_qty_vs_raw',
           count(*) FILTER (WHERE flag_zero_qty),
           dq.raw_metric('transaction_data', 'n_zero_qty'), 'error'
    FROM stg.transactions
    UNION ALL
    SELECT 'transactions', 'flag_zero_qty_correctness',
           count(*) FILTER (WHERE flag_zero_qty IS DISTINCT FROM (quantity = 0)),
           0, 'error'
    FROM stg.transactions
    UNION ALL
    SELECT 'transactions', 'flag_pos_retail_disc_vs_raw',
           count(*) FILTER (WHERE flag_positive_retail_disc),
           dq.raw_metric('transaction_data', 'n_positive_retail_disc'), 'error'
    FROM stg.transactions
    UNION ALL
    SELECT 'transactions', 'flag_pos_retail_disc_correctness',
           count(*) FILTER (WHERE flag_positive_retail_disc IS DISTINCT FROM (retail_disc > 0)),
           0, 'error'
    FROM stg.transactions
),

-- 5. Трансформации сделали своё дело
transformations (table_name, check_name, actual, expected, severity) AS (
    SELECT 'transactions', 'trans_time_out_of_range',
           count(*) FILTER (WHERE trans_hour NOT BETWEEN 0 AND 23 OR trans_minute NOT BETWEEN 0 AND 59),
           0, 'error'
    FROM stg.transactions
    UNION ALL
    SELECT 'transactions', 'price_missing_with_qty',
           count(*) FILTER (WHERE quantity > 0 AND (price_regular IS NULL OR price_loyalty IS NULL)),
           0, 'error'
    FROM stg.transactions
    UNION ALL
    SELECT 'transactions', 'price_present_zero_qty',
           count(*) FILTER (WHERE quantity = 0 AND (price_regular IS NOT NULL OR price_loyalty IS NOT NULL)),
           0, 'error'
    FROM stg.transactions
    UNION ALL
    SELECT 'transactions', 'price_regular_below_loyalty',
           count(*) FILTER (WHERE price_regular < price_loyalty),
           0, 'warn'
    FROM stg.transactions
    UNION ALL
    SELECT 'products', 'no_description_left',
           count(*) FILTER (WHERE commodity_desc = 'NO COMMODITY DESCRIPTION'
                               OR sub_commodity_desc = 'NO SUBCOMMODITY DESCRIPTION'),
           0, 'error'
    FROM stg.products
    UNION ALL
    SELECT 'products', 'empty_strings_left',
           count(*) FILTER (WHERE trim(department) = '' OR trim(brand) = ''
                               OR trim(commodity_desc) = '' OR trim(sub_commodity_desc) = ''
                               OR trim(product_size) = ''),
           0, 'error'
    FROM stg.products
    UNION ALL
    SELECT 'products', 'size_prefix_left',
           count(*) FILTER (WHERE product_size LIKE '@%' OR product_size LIKE '+%'),
           0, 'error'
    FROM stg.products
    UNION ALL
    SELECT 'households', 'unknown_homeowner_left',
           count(*) FILTER (WHERE homeowner = 'Unknown'),
           0, 'error'
    FROM stg.households
    UNION ALL
    SELECT 'households', 'kids_num_mapping',
           count(*) FILTER (WHERE (kids_num IS NULL) IS DISTINCT FROM (kids = 'None/Unknown')
                               OR kids_num NOT BETWEEN 1 AND 3),
           0, 'error'
    FROM stg.households
    UNION ALL
    SELECT 'households', 'household_size_out_of_range',
           count(*) FILTER (WHERE household_size_num IS NULL OR household_size_num NOT BETWEEN 1 AND 5),
           0, 'error'
    FROM stg.households
    UNION ALL
    SELECT 'households', 'kids_exceed_household_size',
           count(*) FILTER (WHERE kids_num >= household_size_num),
           0, 'warn'
    FROM stg.households
    UNION ALL
    SELECT 'campaigns', 'unknown_campaign_type',
           count(*) FILTER (WHERE campaign_type NOT IN ('A', 'B', 'C')),
           0, 'error'
    FROM stg.campaigns
    UNION ALL
    SELECT 'campaigns', 'duration_mismatch',
           count(*) FILTER (WHERE duration_days IS DISTINCT FROM end_day - start_day + 1 OR duration_days <= 0),
           0, 'error'
    FROM stg.campaigns
),

-- 6. Ссылочная целостность внутри stg
referential (table_name, check_name, actual, expected, severity) AS (
    SELECT 'campaign_households', 'orphan_campaign',
           count(*) FILTER (WHERE campaign_id NOT IN (SELECT campaign_id FROM stg.campaigns)),
           0, 'error'
    FROM stg.campaign_households
    UNION ALL
    SELECT 'coupons', 'orphan_campaign',
           count(*) FILTER (WHERE campaign_id NOT IN (SELECT campaign_id FROM stg.campaigns)),
           0, 'error'
    FROM stg.coupons
    UNION ALL
    SELECT 'coupon_redemptions', 'orphan_campaign',
           count(*) FILTER (WHERE campaign_id NOT IN (SELECT campaign_id FROM stg.campaigns)),
           0, 'error'
    FROM stg.coupon_redemptions
    UNION ALL
    SELECT 'transactions', 'orphan_product',
           count(*) FILTER (WHERE product_id NOT IN (SELECT product_id FROM stg.products)),
           0, 'error'
    FROM stg.transactions
),

all_checks AS (
    SELECT 'completeness'    AS check_type, * FROM completeness
    UNION ALL
    SELECT 'uniqueness',      * FROM uniqueness
    UNION ALL
    SELECT 'reconciliation',  * FROM reconciliation
    UNION ALL
    SELECT 'flags',           * FROM flags
    UNION ALL
    SELECT 'transformations', * FROM transformations
    UNION ALL
    SELECT 'referential',     * FROM referential
)

SELECT
    'stg' AS layer,
    check_type,
    table_name,
    check_name,
    actual,
    expected,
    actual - expected AS difference,
    severity,
    dq.check_status(actual, expected, severity) AS status,
    current_timestamp AS checked_at
FROM all_checks;