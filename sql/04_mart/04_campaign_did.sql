CREATE SCHEMA IF NOT EXISTS mart;

CREATE OR REPLACE TABLE mart.campaign_did AS
WITH base AS (
    SELECT
        *,
        spend_during - spend_pre AS delta
    FROM mart.campaign_windows
),
method_data AS (
    SELECT
        campaign_id,
        'naive' AS method,
        1 AS method_order,
        0 AS stratum,
        is_treated,
        spend_during AS outcome
    FROM base
    WHERE is_treated OR is_never_targeted

    UNION ALL

    SELECT 
        campaign_id, 
        'did_never',
        2,
        0,
        is_treated,
        delta
        FROM base
    WHERE is_treated OR is_never_targeted

    UNION ALL

    SELECT 
        campaign_id, 
        'did_clean', 
        3, 
        0, 
        is_treated, 
        delta
    FROM base
    WHERE is_treated OR is_clean_control

    UNION ALL

    SELECT
        b.campaign_id,
        'did_matched',
        4,
        m.match_decile,
        m.group_type = 'treated',
        b.delta
    FROM base AS b
    JOIN mart.control_matching AS m
    USING (campaign_id, household_key)

    UNION ALL

    SELECT
    campaign_id,
    'placebo_clean',
    5,
    0,
    is_treated,
    spend_pre - spend_prepre
    FROM base
    WHERE is_treated OR is_clean_control
),
group_stats AS (
    SELECT
        campaign_id,
        method,
        method_order,
        stratum,
        COUNT(outcome) FILTER (WHERE is_treated) AS n_t,
        COUNT(outcome) FILTER (WHERE NOT is_treated) AS n_c,
        AVG(outcome) FILTER (WHERE is_treated) AS mean_t,
        AVG(outcome) FILTER (WHERE NOT is_treated) AS mean_c,
        var_samp(outcome) FILTER (WHERE is_treated) AS var_t,
        var_samp(outcome) FILTER (WHERE NOT is_treated) AS var_c
    FROM method_data
    GROUP BY campaign_id, method, method_order, stratum
),
effects AS (
    SELECT
        *,
        mean_t - mean_c AS effect,
        var_t / NULLIF(n_t, 0) + var_c / NULLIF(n_c, 0) AS effect_var
    FROM group_stats
    WHERE method <> 'did_matched'
       OR (n_t >= 2 AND n_c >= 2)
),
weighted AS (
    SELECT
        *,
        n_t * 1.0 / NULLIF(sum(n_t) OVER (PARTITION BY campaign_id, method), 0) AS weight
    FROM effects
),
results AS (
    SELECT
        campaign_id,
        method,
        method_order,
        SUM(weight * effect) AS effect_per_hh_day,
        SQRT(sum(weight * weight * effect_var)) AS se,
        SUM(n_t) AS n_treated,
        SUM(n_c) AS n_control
    FROM weighted
    GROUP BY campaign_id, method, method_order
)


SELECT
    r.campaign_id,
    c.campaign_type,
    c.window_days,
    r.method,
    r.method_order,
    r.effect_per_hh_day,
    r.se,
    r.effect_per_hh_day - 1.96 * r.se AS ci_low,
    r.effect_per_hh_day + 1.96 * r.se AS ci_high,
    r.n_treated,
    r.n_control
FROM results AS r
JOIN (
    SELECT DISTINCT campaign_id, campaign_type, window_days
    FROM base
) AS c USING (campaign_id);