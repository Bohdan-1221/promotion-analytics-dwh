CREATE SCHEMA IF NOT EXISTS mart;

CREATE OR REPLACE TABLE mart.control_matching AS
WITH eligible AS (
    SELECT
        campaign_id,
        household_key,
        CASE WHEN is_treated THEN 'treated' ELSE 'control' END AS group_type,
        spend_prepre
    FROM mart.campaign_windows
    WHERE is_treated OR is_clean_control
)
SELECT
    campaign_id,
    household_key,
    group_type,
    spend_prepre,
    NTILE(10) OVER (
        PARTITION BY campaign_id
        ORDER BY spend_prepre, household_key
    ) AS match_decile
FROM eligible;