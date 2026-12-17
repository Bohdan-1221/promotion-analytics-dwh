CREATE SCHEMA IF NOT EXISTS mart;

CREATE OR REPLACE TABLE mart.campaign_economics AS
WITH scenarios AS (
    SELECT *
    FROM (VALUES
        ('low',  0.20::DOUBLE, 0.25::DOUBLE),
        ('base', 0.25::DOUBLE, 0.50::DOUBLE),
        ('high', 0.30::DOUBLE, 1.00::DOUBLE)
    ) AS s(scenario, gross_margin, contact_cost)
),
base AS (
    SELECT
        w.campaign_id,
        w.household_key,
        w.window_days,
        w.pre_from,
        w.start_day - 1          AS pre_to,
        w.start_day              AS during_from,
        w.end_day_capped         AS during_to,
        m.group_type,
        m.match_decile
    FROM mart.campaign_windows AS w
    JOIN mart.control_matching AS m
      USING (campaign_id, household_key)
),
discounts AS (
    SELECT
        b.campaign_id,
        b.household_key,
        b.group_type,
        b.match_decile,
        coalesce(sum(l.loyalty_discount_cost + l.coupon_match_cost)
                 FILTER (WHERE l.day BETWEEN b.pre_from AND b.pre_to), 0)
            / b.window_days                                            AS retailer_pre,
        coalesce(sum(l.loyalty_discount_cost + l.coupon_match_cost)
                 FILTER (WHERE l.day BETWEEN b.during_from AND b.during_to), 0)
            / b.window_days                                            AS retailer_during,
        coalesce(sum(l.manufacturer_coupon_cost)
                 FILTER (WHERE l.day BETWEEN b.pre_from AND b.pre_to), 0)
            / b.window_days                                            AS manufacturer_pre,
        coalesce(sum(l.manufacturer_coupon_cost)
                 FILTER (WHERE l.day BETWEEN b.during_from AND b.during_to), 0)
            / b.window_days                                            AS manufacturer_during
    FROM base AS b
    LEFT JOIN dwh.fct_sales_line AS l
           ON l.household_key = b.household_key
          AND l.day BETWEEN b.pre_from AND b.during_to
    GROUP BY b.campaign_id, b.household_key, b.group_type, b.match_decile,
             b.window_days, b.pre_from, b.pre_to, b.during_from, b.during_to
),
decile_stats AS (
    SELECT
        campaign_id,
        match_decile,
        count(*) FILTER (WHERE group_type = 'treated')                            AS n_t,
        count(*) FILTER (WHERE group_type = 'control')                            AS n_c,
        avg(retailer_during - retailer_pre) FILTER (WHERE group_type = 'treated')
      - avg(retailer_during - retailer_pre) FILTER (WHERE group_type = 'control') AS retailer_effect,
        avg(manufacturer_during - manufacturer_pre) FILTER (WHERE group_type = 'treated')
      - avg(manufacturer_during - manufacturer_pre) FILTER (WHERE group_type = 'control') AS manufacturer_effect
    FROM discounts
    GROUP BY campaign_id, match_decile
),
discount_effects AS (
    SELECT
        campaign_id,
        sum(n_t * retailer_effect)     * 1.0 / sum(n_t)  AS retailer_cost_per_hh_day,
        sum(n_t * manufacturer_effect) * 1.0 / sum(n_t)  AS manufacturer_cost_per_hh_day,
        sum(n_t)                                          AS n_treated_cost
    FROM decile_stats
    WHERE n_t >= 2 AND n_c >= 2
    GROUP BY campaign_id
),
campaign_level AS (
    SELECT
        d.campaign_id,
        d.campaign_type,
        d.window_days,
        d.n_treated,
        e.n_treated_cost,
        d.effect_per_hh_day,
        d.effect_per_hh_day * d.window_days * d.n_treated               AS incremental_sales,
        d.ci_low  * d.window_days * d.n_treated                         AS incremental_sales_ci_low,
        d.ci_high * d.window_days * d.n_treated                         AS incremental_sales_ci_high,
        e.retailer_cost_per_hh_day     * d.window_days * d.n_treated    AS incremental_retailer_cost,
        e.manufacturer_cost_per_hh_day * d.window_days * d.n_treated    AS incremental_manufacturer_cost
    FROM mart.campaign_did AS d
    LEFT JOIN discount_effects AS e
      USING (campaign_id)
    WHERE d.method = 'did_matched'
)
SELECT
    c.campaign_id,
    c.campaign_type,
    c.window_days,
    c.n_treated,
    c.n_treated_cost,
    c.effect_per_hh_day,
    c.incremental_sales,
    c.incremental_sales_ci_low,
    c.incremental_sales_ci_high,
    c.incremental_retailer_cost,
    c.incremental_manufacturer_cost,

    c.incremental_retailer_cost / NULLIF(c.incremental_sales, 0)          AS breakeven_margin_point,
    c.incremental_retailer_cost / NULLIF(c.incremental_sales_ci_high, 0)  AS breakeven_margin_best_case,

    s.scenario,
    s.gross_margin,
    s.contact_cost,
    c.n_treated * s.contact_cost                                          AS contact_cost_total,

    c.incremental_sales * s.gross_margin
      - c.incremental_retailer_cost
      - c.n_treated * s.contact_cost                                      AS net_result_point,

    c.incremental_sales_ci_high * s.gross_margin
      - c.incremental_retailer_cost
      - c.n_treated * s.contact_cost                                      AS net_result_best_case,

    (c.incremental_sales * s.gross_margin - c.incremental_retailer_cost)
      / NULLIF(c.n_treated, 0)                                            AS breakeven_contact_cost_point
FROM campaign_level AS c
CROSS JOIN scenarios AS s;