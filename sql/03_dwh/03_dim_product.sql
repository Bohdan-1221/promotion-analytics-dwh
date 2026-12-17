CREATE SCHEMA IF NOT EXISTS dwh;

CREATE OR REPLACE TABLE dwh.dim_product AS
WITH sold AS (
    SELECT DISTINCT product_id
    FROM stg.transactions
)

SELECT
    p.product_id,
    p.manufacturer_id,
    p.department,
    p.brand,
    p.is_private_label,
    p.commodity_desc,
    p.sub_commodity_desc,
    p.product_size,
    (s.product_id IS NOT NULL) AS ever_sold
FROM stg.products AS p
LEFT JOIN sold AS s USING (product_id);