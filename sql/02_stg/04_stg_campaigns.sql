CREATE SCHEMA IF NOT EXISTS stg;

CREATE OR REPLACE TABLE stg.campaigns AS
SELECT
    CAMPAIGN  as campaign_id,
    REPLACE(DESCRIPTION, 'Type', '') AS campaign_type,
    START_DAY as start_day,
    END_DAY as end_day,
    END_DAY - START_DAY + 1 AS duration_days
FROM raw.campaign_desc; 