CREATE SCHEMA IF NOT EXISTS dwh;

CREATE OR REPLACE TABLE dwh.dim_household AS
WITH purchase AS (
    SELECT
        household_key,
        MIN(day) AS first_purchase_day,
        MAX(day) AS last_purchase_day
    FROM stg.transactions
    GROUP BY household_key
),
campaigns AS (
    SELECT
        household_key,
        COUNT(DISTINCT campaign_id) AS n_campaigns_received
    FROM stg.campaign_households
    GROUP BY household_key
)

SELECT
    p.household_key,
    (d.household_key IS NOT NULL) AS has_demographics,
    d.age_group,
    d.age_group_num,
    d.household_size,
    d.household_size_num,
    d.kids,
    d.kids_num,
    d.homeowner,
    p.first_purchase_day,
    p.last_purchase_day,
    COALESCE(c.n_campaigns_received, 0) AS n_campaigns_received,
    (COALESCE(c.n_campaigns_received, 0) > 0) AS ever_targeted
FROM purchase AS p
LEFT JOIN stg.households AS d USING (household_key)
LEFT JOIN campaigns AS c USING (household_key);