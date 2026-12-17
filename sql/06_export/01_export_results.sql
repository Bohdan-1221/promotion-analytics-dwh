COPY (
    SELECT
        campaign_type,
        step_no,
        step_name,
        n_campaigns,
        n_treated,
        round(effect_per_hh_day, 4) AS effect_per_hh_day,
        round(ci_low, 4)            AS ci_low,
        round(ci_high, 4)           AS ci_high,
        round(total_effect_usd, 2)  AS total_effect_usd,
        round(total_ci_low, 2)      AS total_ci_low,
        round(total_ci_high, 2)     AS total_ci_high
    FROM mart.estimate_ladder
    ORDER BY step_no, campaign_type
) TO 'results/estimate_ladder.csv' (HEADER, DELIMITER ',');

COPY (
    SELECT
        d.campaign_id,
        d.campaign_type,
        c.start_day,
        c.end_day,
        d.window_days,
        d.method,
        d.method_order,
        round(d.effect_per_hh_day, 4) AS effect_per_hh_day,
        round(d.se, 4)                AS se,
        round(d.ci_low, 4)            AS ci_low,
        round(d.ci_high, 4)           AS ci_high,
        d.ci_low > 0 OR d.ci_high < 0 AS is_significant,
        d.n_treated,
        d.n_control
    FROM mart.campaign_did d
    JOIN dwh.dim_campaign c USING (campaign_id)
    ORDER BY d.campaign_id, d.method_order
) TO 'results/campaign_effects.csv' (HEADER, DELIMITER ',');

COPY (
    SELECT DISTINCT
        campaign_id,
        campaign_type,
        window_days,
        n_treated,
        round(effect_per_hh_day, 4)              AS effect_per_hh_day,
        round(incremental_sales, 2)              AS incremental_sales,
        round(incremental_sales_ci_low, 2)       AS incremental_sales_ci_low,
        round(incremental_sales_ci_high, 2)      AS incremental_sales_ci_high,
        round(incremental_retailer_cost, 2)      AS incremental_retailer_cost,
        round(incremental_manufacturer_cost, 2)  AS incremental_manufacturer_cost
    FROM mart.campaign_economics
    ORDER BY campaign_id
) TO 'results/campaign_economics_base.csv' (HEADER, DELIMITER ',');

COPY (
    SELECT
        campaign_id,
        campaign_type,
        scenario,
        gross_margin,
        contact_cost,
        round(net_result_point, 2)             AS net_result_point,
        round(net_result_best_case, 2)         AS net_result_best_case,
        round(breakeven_margin_point, 4)       AS breakeven_margin_point,
        round(breakeven_contact_cost_point, 4) AS breakeven_contact_cost_point
    FROM mart.campaign_economics
    ORDER BY campaign_id, gross_margin
) TO 'results/campaign_economics_scenarios.csv' (HEADER, DELIMITER ',');

COPY (
    SELECT
        campaign_id,
        campaign_type,
        n_redemptions,
        n_matched,
        n_recent_buyers,
        n_new_to_product,
        round(share_matched, 4)            AS share_matched,
        round(share_recent_buyers, 4)      AS share_recent_buyers,
        round(share_new_to_product, 4)     AS share_new_to_product,
        round(coupon_cost, 2)              AS coupon_cost,
        round(manufacturer_cost, 2)        AS manufacturer_cost,
        round(retailer_match_cost, 2)      AS retailer_match_cost,
        round(share_cost_recent_buyers, 4) AS share_cost_recent_buyers
    FROM mart.coupon_effectiveness
    ORDER BY campaign_id
) TO 'results/coupon_effectiveness.csv' (HEADER, DELIMITER ',');

COPY (
    WITH groups AS (
        SELECT campaign_id, campaign_type, 'treated'        AS group_name, spend_prepre, spend_pre, spend_during, spend_post
        FROM mart.campaign_windows WHERE is_treated
        UNION ALL
        SELECT campaign_id, campaign_type, 'never_targeted',               spend_prepre, spend_pre, spend_during, spend_post
        FROM mart.campaign_windows WHERE is_never_targeted
        UNION ALL
        SELECT campaign_id, campaign_type, 'clean_control',                spend_prepre, spend_pre, spend_during, spend_post
        FROM mart.campaign_windows WHERE is_clean_control
    )
    SELECT
        campaign_id,
        campaign_type,
        group_name,
        count(*)                     AS n_households,
        round(avg(spend_prepre), 4)  AS avg_spend_prepre,
        round(avg(spend_pre), 4)     AS avg_spend_pre,
        round(avg(spend_during), 4)  AS avg_spend_during,
        round(avg(spend_post), 4)    AS avg_spend_post
    FROM groups
    GROUP BY ALL
    HAVING count(*) >= 10
    ORDER BY campaign_id, group_name
) TO 'results/group_balance.csv' (HEADER, DELIMITER ',');