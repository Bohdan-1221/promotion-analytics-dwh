CREATE SCHEMA IF NOT EXISTS stg;

CREATE OR REPLACE TABLE stg.coupon_redemptions AS
SELECT
    household_key,
    DAY AS day,
    COUPON_UPC AS coupon_upc,
    CAMPAIGN as campaign_id
FROM raw.coupon_redempt;