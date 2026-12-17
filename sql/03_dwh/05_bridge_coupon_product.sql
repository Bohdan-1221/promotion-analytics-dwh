CREATE SCHEMA IF NOT EXISTS dwh;

CREATE OR REPLACE VIEW dwh.bridge_coupon_product AS
SELECT DISTINCT
    campaign_id,
    coupon_upc,
    product_id
FROM stg.coupons;
