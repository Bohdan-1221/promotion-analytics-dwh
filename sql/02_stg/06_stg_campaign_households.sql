CREATE SCHEMA IF NOT EXISTS stg;

CREATE OR REPLACE TABLE stg.campaign_households AS
SELECT
    household_key,
    CAMPAIGN AS campaign_id,
    replace(DESCRIPTION, 'Type', '') AS campaign_type
FROM raw.campaign_table;