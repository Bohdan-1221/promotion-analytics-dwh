CREATE SCHEMA IF NOT EXISTS mart;

CREATE OR REPLACE TABLE mart.campaign_economics AS
WITH base AS (
    SELECT
        w.campaign_id,
        w.household_key,
        w.window_days,
        w.pre_from,
        w.start_day - 1 AS pre_to,
        w.start_day AS during_from,
        w.end_day_capped AS during_to,
        m.group_type,
        m.match_decile
    FROM mart.campaign_windows AS w
    JOIN mart.control_matching AS m
      USING (campaign_id, household_key)
),
disCOUNTs AS (
    SELECT
        b.campaign_id,
        b.group_type,
        b.match_decile,
        COALESCE(SUM(l.loyalty_disCOUNT_cost + l.coupon_match_cost)
                 FILTER (WHERE l.day BETWEEN b.pre_from AND b.pre_to), 0) / b.window_days AS retailer_pre,
        COALESCE(SUM(l.loyalty_disCOUNT_cost + l.coupon_match_cost)
                 FILTER (WHERE l.day BETWEEN b.during_from AND b.during_to), 0) / b.window_days AS retailer_during,
        COALESCE(SUM(l.manufacturer_coupon_cost)
                 FILTER (WHERE l.day BETWEEN b.pre_from AND b.pre_to), 0) / b.window_days AS manufacturer_pre,
        COALESCE(SUM(l.manufacturer_coupon_cost)
                 FILTER (WHERE l.day BETWEEN b.during_from AND b.during_to), 0) / b.window_days AS manufacturer_during
    FROM base AS b
    LEFT JOIN dwh.fct_sales_line AS l
           ON l.household_key = b.household_key
          AND l.day BETWEEN b.pre_from AND b.during_to
    GROUP BY b.campaign_id, b.household_key, b.group_type, b.match_decile, b.window_days, b.pre_from, b.pre_to, b.during_from, b.during_to
),
decile_effects AS (
    SELECT
        campaign_id,
        COUNT(*) FILTER (WHERE group_type = 'treated') AS n_t,
        COUNT(*) FILTER (WHERE group_type = 'control') AS n_c,
        AVG(retailer_during - retailer_pre) FILTER (WHERE group_type = 'treated')- AVG(retailer_during - retailer_pre) FILTER (WHERE group_type = 'control') AS retailer_effect,
        AVG(manufacturer_during - manufacturer_pre) FILTER (WHERE group_type = 'treated') - AVG(manufacturer_during - manufacturer_pre) FILTER (WHERE group_type = 'control') AS manufacturer_effect
    FROM disCOUNTs
    GROUP BY campaign_id, match_decile
),
cost_effects AS (
    SELECT
        campaign_id,
        SUM(n_t * retailer_effect) / SUM(n_t) AS retailer_cost_per_hh_day,
        SUM(n_t * manufacturer_effect) / SUM(n_t) AS manufacturer_cost_per_hh_day
    FROM decile_effects
    WHERE n_t >= 2 AND n_c >= 2
    GROUP BY campaign_id
)
SELECT
    d.campaign_id,
    d.campaign_type,
    d.window_days,
    d.n_treated,
    d.effect_per_hh_day,
    d.effect_per_hh_day * d.window_days * d.n_treated AS incremental_sales,
    d.ci_low * d.window_days * d.n_treated AS incremental_sales_ci_low,
    d.ci_high * d.window_days * d.n_treated AS incremental_sales_ci_high,
    e.retailer_cost_per_hh_day * d.window_days * d.n_treated AS incremental_retailer_cost,
    e.manufacturer_cost_per_hh_day * d.window_days * d.n_treated AS incremental_manufacturer_cost
FROM mart.campaign_did AS d
LEFT JOIN cost_effects AS e
  USING (campaign_id)
WHERE d.method = 'did_matched';