CREATE SCHEMA IF NOT EXISTS stg;

CREATE OR REPLACE TABLE stg.coupons AS
SELECT DISTINCT
    COUPON_UPC  AS coupon_upc,
    PRODUCT_ID  AS product_id,
    CAMPAIGN    AS campaign_id
FROM raw.coupon;