CREATE SCHEMA IF NOT EXISTS stg;

CREATE OR REPLACE TABLE stg.products AS
SELECT
    PRODUCT_ID AS product_id,
    MANUFACTURER AS manufacturer_id,
    NULLIF(TRIM(DEPARTMENT), '') AS department,
    NULLIF(TRIM(BRAND), '') AS brand,
    (NULLIF(TRIM(BRAND), '') = 'Private') AS is_private_label,
    NULLIF(TRIM(COMMODITY_DESC), '') AS commodity_desc,
    NULLIF(TRIM(SUB_COMMODITY_DESC), '') AS sub_commodity_desc,
    NULLIF(TRIM(REGEXP_REPLACE(TRIM(CURR_SIZE_OF_PRODUCT), '^[@+]\s*', '')), '') AS product_size
FROM raw.product;