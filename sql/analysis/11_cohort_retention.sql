-- =============================================================================
-- 11_cohort_retention.sql
-- Q: Do customers stay, and does that differ by when they joined?
-- Logo and revenue retention by quarterly signup cohort. Cells a cohort has not
-- lived through yet are NULL, never zero.
-- Techniques: cohort grid via CROSS JOIN, conditional pivot with FILTER.
-- =============================================================================

CREATE TABLE analytics.cohort_retention AS
WITH cohorts AS (
    SELECT date_trunc('quarter', signup_date)::date AS cohort_quarter, customer_id
    FROM core.dim_customer
),
sizes AS (SELECT cohort_quarter, count(*) AS cohort_size FROM cohorts GROUP BY 1),
activity AS (
    SELECT c.cohort_quarter, f.months_since_signup AS age,
           count(DISTINCT f.customer_id) AS active, sum(f.revenue) AS revenue
    FROM core.fact_customer_month f JOIN cohorts c USING (customer_id)
    GROUP BY 1, 2
),
grid AS (
    SELECT s.cohort_quarter, s.cohort_size, a.age
    FROM sizes s CROSS JOIN generate_series(0, 48) AS a(age)
    -- observable only if the youngest member of the cohort has reached this age
    WHERE (s.cohort_quarter + interval '3 months - 1 day' + make_interval(months => a.age)) <= date '2024-12-31'
)
SELECT g.cohort_quarter, g.cohort_size, g.age AS months_since_signup,
       coalesce(a.active, 0)                                       AS active_customers,
       round(coalesce(a.active, 0)::numeric / g.cohort_size, 4)    AS logo_retention,
       round(coalesce(a.revenue, 0) / first_value(a.revenue) OVER (PARTITION BY g.cohort_quarter ORDER BY g.age), 4)
                                                                   AS revenue_retention
FROM grid g LEFT JOIN activity a ON a.cohort_quarter = g.cohort_quarter AND a.age = g.age;

-- Readable pivot for the README
CREATE VIEW analytics.v_cohort_retention_pivot AS
SELECT to_char(cohort_quarter, 'YYYY-"Q"Q') AS cohort, cohort_size,
       max(logo_retention) FILTER (WHERE months_since_signup = 3)  AS m3,
       max(logo_retention) FILTER (WHERE months_since_signup = 6)  AS m6,
       max(logo_retention) FILTER (WHERE months_since_signup = 12) AS m12,
       max(logo_retention) FILTER (WHERE months_since_signup = 18) AS m18,
       max(logo_retention) FILTER (WHERE months_since_signup = 24) AS m24,
       max(logo_retention) FILTER (WHERE months_since_signup = 36) AS m36
FROM analytics.cohort_retention
GROUP BY cohort_quarter, cohort_size
ORDER BY cohort_quarter;

SELECT * FROM analytics.v_cohort_retention_pivot;

SELECT months_since_signup,
       round(percentile_cont(0.5) WITHIN GROUP (ORDER BY logo_retention)::numeric, 4) AS median_logo_retention,
       round(percentile_cont(0.5) WITHIN GROUP (ORDER BY revenue_retention)::numeric, 4) AS median_revenue_retention,
       count(*) AS cohorts_observed
FROM analytics.cohort_retention
WHERE months_since_signup IN (3, 6, 12, 18, 24, 36)
GROUP BY 1 ORDER BY 1;
