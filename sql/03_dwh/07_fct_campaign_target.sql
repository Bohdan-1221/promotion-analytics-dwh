CREATE SCHEMA IF NOT EXISTS dwh;

CREATE OR REPLACE VIEW dwh.fct_campaign_target AS
SELECT
    household_key,
    campaign_id
FROM stg.campaign_households;