CREATE SCHEMA IF NOT EXISTS dwh;

CREATE OR REPLACE TABLE dwh.dim_day AS
WITH days AS (
    SELECT range AS day
    FROM range(1, 712)
),
weeks AS (
    SELECT DISTINCT
        day,
        week_no
    FROM stg.transactions
),
camp AS (
    SELECT
        d.day,
        COUNT(c.campaign_id) AS n_active_campaigns
    FROM days AS d
    LEFT JOIN stg.campaigns AS c
           ON d.day BETWEEN c.start_day AND c.end_day
    GROUP BY d.day
)

SELECT
    d.day,
    w.week_no,
    c.n_active_campaigns,
    c.n_active_campaigns > 0 AS is_campaign_period
FROM days AS d
LEFT JOIN weeks AS w USING (day)
LEFT JOIN camp  AS c USING (day);