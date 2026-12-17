CREATE SCHEMA IF NOT EXISTS mart;

CREATE OR REPLACE TABLE mart.campaign_windows AS
WITH data_end AS (
    SELECT max(day) AS last_day
    FROM dwh.dim_day
),
windows AS (
    SELECT
        c.campaign_id,
        c.campaign_type,
        c.start_day,
        least(c.end_day, e.last_day)                         AS end_day_capped,
        least(c.end_day, e.last_day) - c.start_day + 1       AS window_days,
        c.end_day > e.last_day                               AS during_truncated,
        c.start_day - (least(c.end_day, e.last_day) - c.start_day + 1) AS pre_from,
        c.start_day - 1                                      AS pre_to,
        c.start_day - 2 * (least(c.end_day, e.last_day) - c.start_day + 1) AS prepre_from,
        least(c.end_day, e.last_day) + 1                     AS post_from,
        least(c.end_day, e.last_day)
            + (least(c.end_day, e.last_day) - c.start_day + 1) AS post_to,
        least(c.end_day, e.last_day)
            + (least(c.end_day, e.last_day) - c.start_day + 1) > e.last_day AS post_truncated
    FROM dwh.dim_campaign AS c
    CROSS JOIN data_end AS e
),
grid AS (
    SELECT
        w.*,
        h.household_key,
        h.ever_targeted
    FROM windows AS w
    CROSS JOIN dwh.dim_household AS h
),
groups AS (
    SELECT
        g.*,
        t.household_key IS NOT NULL AS is_treated,
        NOT g.ever_targeted         AS is_never_targeted,
        NOT EXISTS (
            SELECT 1
            FROM dwh.fct_campaign_target AS t2
            JOIN dwh.dim_campaign AS other
              ON other.campaign_id = t2.campaign_id
            WHERE t2.household_key = g.household_key
              AND other.start_day <= g.post_to
              AND other.end_day   >= g.pre_from
        )                           AS is_clean_control
    FROM grid AS g
    LEFT JOIN dwh.fct_campaign_target AS t
           ON t.campaign_id   = g.campaign_id
          AND t.household_key = g.household_key
),
spend AS (
    SELECT
        g.campaign_id,
        g.household_key,
        sum(l.sales_value)           FILTER (WHERE l.day BETWEEN g.prepre_from AND g.pre_from - 1) AS sales_prepre,
        sum(l.sales_value)           FILTER (WHERE l.day BETWEEN g.pre_from  AND g.pre_to)         AS sales_pre,
        sum(l.sales_value)           FILTER (WHERE l.day BETWEEN g.start_day AND g.end_day_capped) AS sales_during,
        sum(l.sales_value)           FILTER (WHERE l.day BETWEEN g.post_from AND g.post_to)        AS sales_post,
        sum(l.loyalty_discount_cost) FILTER (WHERE l.day BETWEEN g.pre_from  AND g.pre_to)         AS loyalty_pre,
        sum(l.loyalty_discount_cost) FILTER (WHERE l.day BETWEEN g.start_day AND g.end_day_capped) AS loyalty_during,
        sum(l.loyalty_discount_cost) FILTER (WHERE l.day BETWEEN g.post_from AND g.post_to)        AS loyalty_post
    FROM groups AS g
    JOIN dwh.fct_sales_line AS l
      ON l.household_key = g.household_key
     AND l.day BETWEEN g.prepre_from AND g.post_to
    GROUP BY g.campaign_id, g.household_key
)
SELECT
    g.campaign_id,
    g.campaign_type,
    g.household_key,
    g.is_treated,
    g.is_never_targeted,
    g.is_clean_control,
    g.start_day,
    g.end_day_capped,
    g.window_days,
    g.prepre_from,
    g.pre_from,
    g.post_to,
    g.during_truncated,
    g.post_truncated,
    coalesce(s.sales_prepre, 0)   / g.window_days AS spend_prepre,
    coalesce(s.sales_pre, 0)      / g.window_days AS spend_pre,
    coalesce(s.sales_during, 0)   / g.window_days AS spend_during,
    coalesce(s.sales_post, 0)     / g.window_days AS spend_post,
    coalesce(s.loyalty_pre, 0)    / g.window_days AS loyalty_cost_pre,
    coalesce(s.loyalty_during, 0) / g.window_days AS loyalty_cost_during,
    coalesce(s.loyalty_post, 0)   / g.window_days AS loyalty_cost_post
FROM groups AS g
LEFT JOIN spend AS s
       ON s.campaign_id   = g.campaign_id
      AND s.household_key = g.household_key;