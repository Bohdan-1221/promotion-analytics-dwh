CREATE SCHEMA IF NOT EXISTS dwh;

CREATE OR REPLACE TABLE dwh.dim_campaign AS
WITH n_households_targeted AS (
    SELECT
        campaign_id,
        COUNT(DISTINCT household_key) AS n_households_targeted
    FROM stg.campaign_households
    GROUP BY campaign_id
),

n_coupons AS (
    SELECT
        campaign_id,
        COUNT(DISTINCT coupon_upc) AS n_coupons
    FROM stg.coupons
    GROUP BY campaign_id
),

n_redemptions AS (
    SELECT
        campaign_id,
        COUNT(*) AS n_redemptions
    FROM stg.coupon_redemptions
    GROUP BY campaign_id
)

SELECT
    c.campaign_id,
    c.campaign_type,
    c.start_day,
    c.end_day,
    c.duration_days,
    COALESCE(h.n_households_targeted, 0) AS n_households_targeted,
    COALESCE(cp.n_coupons, 0) AS n_coupons,
    COALESCE(r.n_redemptions, 0) AS n_redemptions
FROM stg.campaigns AS c
LEFT JOIN n_households_targeted AS h USING (campaign_id)
LEFT JOIN n_coupons AS cp USING (campaign_id)
LEFT JOIN n_redemptions AS r USING (campaign_id);