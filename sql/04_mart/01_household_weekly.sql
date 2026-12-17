-- Вопрос: сколько тратит каждое домохозяйство по неделям?

CREATE SCHEMA IF NOT EXISTS mart;

CREATE OR REPLACE VIEW mart.household_weekly AS
WITH spend AS (
    SELECT
        f.household_key,
        d.week_no,
        SUM(f.sales_value) AS sales_value,
        COUNT(DISTINCT f.basket_id) AS n_baskets,
        SUM(f.loyalty_discount_cost) AS loyalty_discount_cost
    FROM dwh.fct_sales_line AS f
    JOIN dwh.dim_day AS d USING (day)
    GROUP BY f.household_key, d.week_no
),
weeks AS (
    SELECT DISTINCT week_no
    FROM dwh.dim_day
    WHERE week_no IS NOT NULL
),
grid AS (
    SELECT
        h.household_key,
        h.ever_targeted,
        w.week_no
    FROM dwh.dim_household AS h
    CROSS JOIN weeks AS w
)

SELECT
    g.household_key,
    g.week_no,
    g.ever_targeted,
    COALESCE(s.sales_value, 0) AS sales_value,
    COALESCE(s.n_baskets, 0) AS n_baskets,
    COALESCE(s.loyalty_discount_cost, 0) AS loyalty_discount_cost
FROM grid AS g
LEFT JOIN spend AS s USING (household_key, week_no);