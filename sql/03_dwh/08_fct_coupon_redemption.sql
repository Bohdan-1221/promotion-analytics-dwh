CREATE SCHEMA IF NOT EXISTS dwh;

CREATE OR REPLACE VIEW dwh.fct_coupon_redemption AS
SELECT
    household_key,
    day,
    coupon_upc,
    campaign_id
FROM stg.coupon_redemptions;