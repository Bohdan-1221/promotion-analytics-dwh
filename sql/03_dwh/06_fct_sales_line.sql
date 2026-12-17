CREATE SCHEMA IF NOT EXISTS dwh;

CREATE OR REPLACE VIEW dwh.fct_sales_line AS
SELECT
    household_key,
    basket_id,
    product_id,
    store_id,
    day,
    trans_hour,
    trans_minute,
    quantity,
    sales_value,
    customer_paid,
    -retail_disc AS loyalty_discount_cost,
    -coupon_match_disc AS coupon_match_cost,
    retailer_discount_cost,
    manufacturer_coupon_cost,
    coupon_disc < 0 AS is_coupon_used,
    flag_zero_qty,
    flag_zero_sales,
    flag_positive_retail_disc,
    flag_zero_qty_positive_sales
FROM stg.transactions;