CREATE SCHEMA IF NOT EXISTS dq;

CREATE OR REPLACE VIEW dq.mart_checks AS
WITH

-- ==========================================
-- 0. ЭТАЛОН ИЗ DWH
-- ==========================================

ref AS (
    SELECT
        (SELECT count(*)                FROM dwh.dim_household)          AS n_households,
        (SELECT count(*)                FROM dwh.dim_campaign)           AS n_campaigns,
        (SELECT count(DISTINCT campaign_type) FROM dwh.dim_campaign)     AS n_campaign_types,
        (SELECT count(DISTINCT week_no) FROM dwh.dim_day)                AS n_weeks,
        (SELECT max(day)                FROM dwh.dim_day)                AS last_day,
        (SELECT count(*)                FROM dwh.fct_campaign_target)    AS n_targets,
        (SELECT count(*)                FROM dwh.fct_coupon_redemption)  AS n_redemptions,
        (SELECT count(DISTINCT basket_id)          FROM dwh.fct_sales_line) AS n_baskets,
        (SELECT round(sum(sales_value) * 100)      FROM dwh.fct_sales_line) AS sales_cents,
        (SELECT count(*) FROM dwh.dim_campaign
          WHERE end_day > (SELECT max(day) FROM dwh.dim_day))            AS n_campaigns_truncated,
        (SELECT count(DISTINCT method) FROM mart.campaign_did)           AS n_methods,
        (SELECT count(DISTINCT method) FROM mart.campaign_did
          WHERE method <> 'placebo_clean')                               AS n_ladder_methods,
        (SELECT count(DISTINCT scenario) FROM mart.campaign_economics)   AS n_scenarios
),

-- ==========================================
-- 1. ЗЕРНО: ЧИСЛО СТРОК
-- ==========================================

row_counts (table_name, check_name, actual, expected, severity) AS (
    SELECT 'household_weekly', 'row_count',
           (SELECT count(*) FROM mart.household_weekly), n_households * n_weeks, 'error' FROM ref
    UNION ALL
    SELECT 'household_pre_rfm', 'row_count',
           (SELECT count(*) FROM mart.household_pre_rfm), n_households, 'error' FROM ref
    UNION ALL
    SELECT 'campaign_windows', 'row_count',
           (SELECT count(*) FROM mart.campaign_windows), n_campaigns * n_households, 'error' FROM ref
    UNION ALL
    SELECT 'control_matching', 'row_count',
           (SELECT count(*) FROM mart.control_matching),
           (SELECT count(*) FROM mart.campaign_windows WHERE is_treated OR is_clean_control), 'error'
    UNION ALL
    SELECT 'campaign_did', 'row_count',
           (SELECT count(*) FROM mart.campaign_did), n_campaigns * n_methods, 'error' FROM ref
    UNION ALL
    SELECT 'estimate_ladder', 'row_count',
           (SELECT count(*) FROM mart.estimate_ladder), (n_campaign_types + 1) * n_ladder_methods, 'error' FROM ref
    UNION ALL
    SELECT 'campaign_economics', 'row_count',
           (SELECT count(*) FROM mart.campaign_economics), n_campaigns * n_scenarios, 'error' FROM ref
    UNION ALL
    SELECT 'campaign_economics', 'n_scenarios',
           n_scenarios, 3, 'error' FROM ref
    UNION ALL
    SELECT 'coupon_effectiveness', 'row_count',
           (SELECT count(*) FROM mart.coupon_effectiveness), n_campaigns, 'error' FROM ref
),

-- ==========================================
-- 2. УНИКАЛЬНОСТЬ КЛЮЧЕЙ
-- ==========================================

uniqueness (table_name, check_name, actual, expected, severity) AS (
    SELECT 'household_weekly', 'duplicate_keys',
           count(*) - count(DISTINCT (household_key, week_no)), 0, 'error' FROM mart.household_weekly
    UNION ALL
    SELECT 'household_pre_rfm', 'duplicate_keys',
           count(*) - count(DISTINCT household_key), 0, 'error' FROM mart.household_pre_rfm
    UNION ALL
    SELECT 'campaign_windows', 'duplicate_keys',
           count(*) - count(DISTINCT (campaign_id, household_key)), 0, 'error' FROM mart.campaign_windows
    UNION ALL
    SELECT 'control_matching', 'duplicate_keys',
           count(*) - count(DISTINCT (campaign_id, household_key)), 0, 'error' FROM mart.control_matching
    UNION ALL
    SELECT 'campaign_did', 'duplicate_keys',
           count(*) - count(DISTINCT (campaign_id, method)), 0, 'error' FROM mart.campaign_did
    UNION ALL
    SELECT 'estimate_ladder', 'duplicate_keys',
           count(*) - count(DISTINCT (step_name, campaign_type)), 0, 'error' FROM mart.estimate_ladder
    UNION ALL
    SELECT 'campaign_economics', 'duplicate_keys',
           count(*) - count(DISTINCT (campaign_id, scenario)), 0, 'error' FROM mart.campaign_economics
    UNION ALL
    SELECT 'coupon_effectiveness', 'duplicate_keys',
           count(*) - count(DISTINCT campaign_id), 0, 'error' FROM mart.coupon_effectiveness
),

-- ==========================================
-- 3. СВЕРКА С DWH
-- ==========================================

reconciliation (table_name, check_name, actual, expected, severity) AS (
    SELECT 'household_weekly', 'sales_vs_dwh',
           (SELECT round(sum(sales_value) * 100) FROM mart.household_weekly), sales_cents, 'error' FROM ref
    UNION ALL
    SELECT 'household_weekly', 'baskets_vs_dwh',
           (SELECT sum(n_baskets) FROM mart.household_weekly), n_baskets, 'error' FROM ref
    UNION ALL
    SELECT 'campaign_windows', 'treated_vs_dwh',
           (SELECT count(*) FILTER (WHERE is_treated) FROM mart.campaign_windows), n_targets, 'error' FROM ref
    UNION ALL
    SELECT 'campaign_windows', 'treated_per_campaign_mismatch',
           (SELECT count(*)
            FROM (SELECT campaign_id, count(*) FILTER (WHERE is_treated) AS n
                  FROM mart.campaign_windows GROUP BY campaign_id) w
            JOIN dwh.dim_campaign c USING (campaign_id)
            WHERE w.n IS DISTINCT FROM c.n_households_targeted),
           0, 'error'
    UNION ALL
    SELECT 'campaign_did', 'naive_treated_mismatch',
           (SELECT count(*)
            FROM mart.campaign_did d
            JOIN dwh.dim_campaign c USING (campaign_id)
            WHERE d.method = 'naive' AND d.n_treated IS DISTINCT FROM c.n_households_targeted),
           0, 'error'
    UNION ALL
    SELECT 'estimate_ladder', 'all_vs_types_mismatch',
           (SELECT count(*)
            FROM (SELECT step_name,
                         sum(n_treated) FILTER (WHERE campaign_type =  'ALL') AS n_all,
                         sum(n_treated) FILTER (WHERE campaign_type <> 'ALL') AS n_types
                  FROM mart.estimate_ladder GROUP BY step_name)
            WHERE n_all IS DISTINCT FROM n_types),
           0, 'error'
    UNION ALL
    SELECT 'coupon_effectiveness', 'redemptions_vs_dwh',
           (SELECT sum(n_redemptions) FROM mart.coupon_effectiveness), n_redemptions, 'error' FROM ref
),

-- ==========================================
-- 4. ЛОГИКА ГРУПП И ОКОН
-- ==========================================

windows_logic (table_name, check_name, actual, expected, severity) AS (
    SELECT 'campaign_windows', 'treated_and_never',
           count(*) FILTER (WHERE is_treated AND is_never_targeted), 0, 'error' FROM mart.campaign_windows
    UNION ALL
    SELECT 'campaign_windows', 'treated_and_clean',
           count(*) FILTER (WHERE is_treated AND is_clean_control), 0, 'error' FROM mart.campaign_windows
    UNION ALL
    SELECT 'campaign_windows', 'never_not_clean',
           count(*) FILTER (WHERE is_never_targeted AND NOT is_clean_control), 0, 'error' FROM mart.campaign_windows
    UNION ALL
    SELECT 'campaign_windows', 'window_bounds_broken',
           count(*) FILTER (
               WHERE window_days <= 0
                  OR window_days IS DISTINCT FROM end_day_capped - start_day + 1
                  OR pre_from    IS DISTINCT FROM start_day - window_days
                  OR prepre_from IS DISTINCT FROM start_day - 2 * window_days
                  OR end_day_capped > (SELECT last_day FROM ref)
           ), 0, 'error' FROM mart.campaign_windows
    UNION ALL
    SELECT 'campaign_windows', 'post_truncated_flag_wrong',
           count(*) FILTER (WHERE post_truncated IS DISTINCT FROM (post_to > (SELECT last_day FROM ref))),
           0, 'error' FROM mart.campaign_windows
    UNION ALL
    SELECT 'campaign_windows', 'during_truncated_campaigns',
           count(DISTINCT campaign_id) FILTER (WHERE during_truncated),
           (SELECT n_campaigns_truncated FROM ref), 'error' FROM mart.campaign_windows
    UNION ALL
    SELECT 'campaign_windows', 'spend_null_or_negative',
           count(*) FILTER (
               WHERE spend_prepre IS NULL OR spend_pre  IS NULL
                  OR spend_during IS NULL OR spend_post IS NULL
                  OR least(spend_prepre, spend_pre, spend_during, spend_post) < 0
           ), 0, 'error' FROM mart.campaign_windows
    UNION ALL
    SELECT 'control_matching', 'decile_invalid',
           count(*) FILTER (WHERE match_decile IS NULL OR match_decile NOT BETWEEN 1 AND 10),
           0, 'error' FROM mart.control_matching
    UNION ALL
    SELECT 'household_pre_rfm', 'rfm_segment_null',
           count(*) FILTER (WHERE rfm_segment IS NULL), 0, 'error' FROM mart.household_pre_rfm
),

-- ==========================================
-- 5. СТАТИСТИКА
-- ==========================================

stats_logic (table_name, check_name, actual, expected, severity) AS (
    SELECT 'campaign_did', 'ci_broken',
           count(*) FILTER (
               WHERE se < 0
                  OR NOT (ci_low <= effect_per_hh_day AND effect_per_hh_day <= ci_high)
           ), 0, 'error' FROM mart.campaign_did
    UNION ALL
    SELECT 'campaign_did', 'empty_groups',
           count(*) FILTER (WHERE n_treated <= 0 OR n_control <= 0), 0, 'error' FROM mart.campaign_did
    UNION ALL
    SELECT 'campaign_did', 'effect_null',
           count(*) FILTER (WHERE effect_per_hh_day IS NULL), 0, 'warn' FROM mart.campaign_did
    UNION ALL
    SELECT 'estimate_ladder', 'ci_broken',
           count(*) FILTER (
               WHERE NOT (ci_low <= effect_per_hh_day AND effect_per_hh_day <= ci_high)
                  OR NOT (total_ci_low <= total_effect_usd AND total_effect_usd <= total_ci_high)
           ), 0, 'error' FROM mart.estimate_ladder
    UNION ALL
    SELECT 'estimate_ladder', 'naive_not_above_matched',
           CASE
               WHEN n.effect_per_hh_day IS NULL OR m.effect_per_hh_day IS NULL THEN 1
               WHEN n.effect_per_hh_day <= m.effect_per_hh_day                 THEN 1
               ELSE 0
           END,
           0, 'warn'
    FROM      (SELECT effect_per_hh_day FROM mart.estimate_ladder
               WHERE step_name = 'naive'       AND campaign_type = 'ALL') n
    FULL JOIN (SELECT effect_per_hh_day FROM mart.estimate_ladder
               WHERE step_name = 'did_matched' AND campaign_type = 'ALL') m ON true
),

-- ==========================================
-- 6. ЭКОНОМИКА И КУПОНЫ
-- ==========================================

business_logic (table_name, check_name, actual, expected, severity) AS (
    SELECT 'campaign_economics', 'scenarios_per_campaign_mismatch',
           (SELECT count(*)
            FROM (SELECT campaign_id, count(DISTINCT scenario) AS n
                  FROM mart.campaign_economics GROUP BY campaign_id)
            WHERE n <> (SELECT n_scenarios FROM ref)),
           0, 'error'
    UNION ALL
    SELECT 'campaign_economics', 'invalid_parameters',
           count(*) FILTER (WHERE gross_margin NOT BETWEEN 0 AND 1 OR contact_cost < 0),
           0, 'error' FROM mart.campaign_economics
    UNION ALL
    SELECT 'coupon_effectiveness', 'share_out_of_range',
           count(*) FILTER (
               WHERE share_matched        NOT BETWEEN 0 AND 1
                  OR share_recent_buyers  NOT BETWEEN 0 AND 1
                  OR share_new_to_product NOT BETWEEN 0 AND 1
                  OR share_cost_recent_buyers NOT BETWEEN 0 AND 1
           ), 0, 'error' FROM mart.coupon_effectiveness
    UNION ALL
    SELECT 'coupon_effectiveness', 'counts_inconsistent',
           count(*) FILTER (
               WHERE n_matched > n_redemptions
                  OR n_recent_buyers + n_new_to_product > n_redemptions
           ), 0, 'error' FROM mart.coupon_effectiveness
    UNION ALL
    SELECT 'coupon_effectiveness', 'negative_cost',
           count(*) FILTER (WHERE coupon_cost < 0 OR coupon_cost_recent_buyers < 0),
           0, 'error' FROM mart.coupon_effectiveness
),

all_checks AS (
    SELECT 'row_counts'     AS check_type, * FROM row_counts
    UNION ALL
    SELECT 'uniqueness',     * FROM uniqueness
    UNION ALL
    SELECT 'reconciliation', * FROM reconciliation
    UNION ALL
    SELECT 'windows_logic',  * FROM windows_logic
    UNION ALL
    SELECT 'stats_logic',    * FROM stats_logic
    UNION ALL
    SELECT 'business_logic', * FROM business_logic
)

SELECT
    'mart'                                         AS layer,
    check_type,
    table_name,
    check_name,
    actual,
    expected,
    actual - expected                              AS difference,
    severity,
    dq.check_status(actual, expected, severity)    AS status,
    current_timestamp                              AS checked_at
FROM all_checks;