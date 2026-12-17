CREATE SCHEMA IF NOT EXISTS mart;

CREATE OR REPLACE TABLE mart.estimate_ladder AS
WITH base AS (
    SELECT
        campaign_type,
        method_order AS step_no,
        method       AS step_name,
        effect_per_hh_day,
        se,
        n_treated,
        window_days
    FROM mart.campaign_did
    WHERE effect_per_hh_day IS NOT NULL
      AND se IS NOT NULL
      AND n_treated > 0
      AND method <> 'placebo_clean'
),
aggregated AS (
    SELECT
        CASE WHEN GROUPING(campaign_type) = 1 THEN 'ALL' ELSE campaign_type END AS campaign_type,
        step_no,
        step_name,
        count(*)                                                       AS n_campaigns,
        sum(n_treated)                                                 AS n_treated,
        sum(effect_per_hh_day * n_treated) * 1.0 / sum(n_treated)      AS effect_per_hh_day,
        sqrt(sum(power(se * n_treated, 2))) / sum(n_treated)           AS se,
        sum(effect_per_hh_day * window_days * n_treated)               AS total_effect_usd,
        sqrt(sum(power(se * window_days * n_treated, 2)))              AS total_effect_se
    FROM base
    GROUP BY step_no, step_name, ROLLUP(campaign_type)
)
SELECT
    campaign_type,
    step_no,
    step_name,
    n_campaigns,
    n_treated,
    effect_per_hh_day,
    effect_per_hh_day - 1.96 * se AS ci_low,
    effect_per_hh_day + 1.96 * se              AS ci_high,
    total_effect_usd,
    total_effect_usd - 1.96 * total_effect_se  AS total_ci_low,
    total_effect_usd + 1.96 * total_effect_se  AS total_ci_high
FROM aggregated;