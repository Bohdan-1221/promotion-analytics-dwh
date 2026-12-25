CREATE SCHEMA IF NOT EXISTS stg;

CREATE OR REPLACE TABLE stg.transactions AS
SELECT
    household_key,
    BASKET_ID as basket_id,
    PRODUCT_ID as product_id,
    STORE_ID as store_id,
    DAY as day,
    WEEK_NO as week_no, 
    CAST(TRANS_TIME AS INTEGER) // 100 AS trans_hour,
    CAST(TRANS_TIME AS INTEGER) % 100  AS trans_minute,
    QUANTITY as quantity,
    SALES_VALUE as sales_value,
    RETAIL_DISC as retail_disc,
    COUPON_DISC as coupon_disc,
    COUPON_MATCH_DISC as coupon_match_disc,
    (sales_value-retail_disc-coupon_match_disc) / NULLIF(quantity, 0) AS price_regular,
    (sales_value - coupon_match_disc) / NULLIF(quantity, 0) AS price_loyalty,
    sales_value + coupon_disc AS customer_paid,
    -(retail_disc + coupon_match_disc) AS retailer_discount_cost,
    -coupon_disc AS manufacturer_coupon_cost,
    quantity = 0 AS flag_zero_qty,
    sales_value = 0 AS flag_zero_sales,
    retail_disc > 0 AS flag_positive_retail_disc,
    quantity = 0 AND sales_value > 0 AS flag_zero_qty_positive_sales
FROM raw.transaction_data;

