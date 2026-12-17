-- Вопрос: какими покупателями были домохозяйства до кампаний?

CREATE SCHEMA IF NOT EXISTS mart;


CREATE OR REPLACE TABLE mart.household_pre_rfm AS
WITH base AS (
    SELECT
        f.household_key,
        p.baseline_end_day - MAX(f.day) AS recency,
        COUNT(DISTINCT f.basket_id) AS frequency,
        SUM(f.sales_value) AS monetary
    FROM dwh.fct_sales_line AS f
    CROSS JOIN mart.params AS p
    WHERE f.day <= p.baseline_end_day
    GROUP BY f.household_key, p.baseline_end_day
),
scored AS (
    SELECT
        *,
        NTILE(5) OVER (ORDER BY recency DESC, household_key) AS r_score,
        NTILE(5) OVER (ORDER BY frequency, household_key) AS f_score,
        NTILE(5) OVER (ORDER BY monetary, household_key) AS m_score
    FROM base
)

SELECT
    h.household_key,
    s.recency,
    s.frequency,
    s.monetary,
    s.r_score,
    s.f_score,
    s.m_score,
    CASE
        WHEN s.household_key IS NULL THEN 'no_baseline'
        WHEN s.r_score >= 4 AND s.f_score >= 4 THEN 'best'
        WHEN s.r_score <= 2 AND s.f_score >= 4 THEN 'at_risk'
        WHEN s.f_score >= 4 THEN 'loyal'
        WHEN s.m_score >= 4 THEN 'big_spenders'
        WHEN s.r_score >= 4 AND s.f_score <= 2 THEN 'promising'
        WHEN s.r_score <= 2 AND s.f_score <= 2 THEN 'inactive'
        ELSE 'other'
    END AS rfm_segment
FROM dwh.dim_household AS h
LEFT JOIN scored AS s USING (household_key);
   