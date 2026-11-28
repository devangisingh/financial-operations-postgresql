-- =============================================================================
-- 13_survival_curve.sql
-- Q: When do customers churn? Kaplan-Meier survival curves written in SQL.
-- S(t) = product over months <= t of (1 - churned_t / at_risk_t), computed as
-- exp(sum(ln(...))) with a running window. Active customers are censored at
-- 2024-12-31, so recent signups are handled correctly.
-- =============================================================================

CREATE TABLE analytics.survival_curve AS
WITH d AS (
    SELECT CASE WHEN usage_score IS NULL THEN 'Unknown'
                WHEN usage_score <= 40 THEN '0-40' WHEN usage_score <= 60 THEN '41-60'
                WHEN usage_score <= 80 THEN '61-80' ELSE '81-100' END AS grp,
           floor((coalesce(churn_date, date '2024-12-31') - signup_date) / 30.44)::int AS months,
           is_churned AS event
    FROM core.dim_customer
    UNION ALL
    SELECT 'All customers', floor((coalesce(churn_date, date '2024-12-31') - signup_date) / 30.44)::int, is_churned
    FROM core.dim_customer
),
timeline AS (
    SELECT g.grp, t.month
    FROM (SELECT DISTINCT grp FROM d) g CROSS JOIN generate_series(0, 59) AS t(month)
),
life_table AS (
    SELECT tl.grp, tl.month,
           (SELECT count(*) FROM d WHERE d.grp = tl.grp AND d.months >= tl.month)                 AS at_risk,
           (SELECT count(*) FROM d WHERE d.grp = tl.grp AND d.months = tl.month AND d.event)       AS churned
    FROM timeline tl
)
SELECT grp AS usage_band, month AS months_since_signup, at_risk, churned,
       round(exp(sum(ln(1 - churned::numeric / NULLIF(at_risk, 0))) OVER
                 (PARTITION BY grp ORDER BY month ROWS UNBOUNDED PRECEDING)), 4) AS survival
FROM life_table
WHERE at_risk > 0;

CREATE VIEW analytics.v_survival_milestones AS
SELECT usage_band,
       max(survival) FILTER (WHERE months_since_signup = 6)  AS s6,
       max(survival) FILTER (WHERE months_since_signup = 12) AS s12,
       max(survival) FILTER (WHERE months_since_signup = 24) AS s24,
       max(survival) FILTER (WHERE months_since_signup = 36) AS s36,
       max(survival) FILTER (WHERE months_since_signup = 48) AS s48,
       sum(churned) FILTER (WHERE months_since_signup >= 25) AS churn_events_after_month_24
FROM analytics.survival_curve
GROUP BY usage_band
ORDER BY usage_band;

SELECT * FROM analytics.v_survival_milestones;
