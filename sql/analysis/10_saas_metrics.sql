-- =============================================================================
-- 10_saas_metrics.sql
-- Q: How is the business growing? Monthly revenue, customers, churn, ARPA, NRR.
-- Techniques: generate_series spine, LAG, FILTER, window frames, self-join.
-- =============================================================================

CREATE TABLE analytics.monthly_metrics AS
WITH months AS (
    SELECT generate_series(date '2020-01-01', date '2024-12-01', interval '1 month')::date AS month
),
billed AS (
    SELECT month, sum(revenue) AS revenue, count(*) AS active_customers,
           count(*) FILTER (WHERE is_first_month) AS new_customers,
           sum(revenue) FILTER (WHERE is_first_month) AS new_customer_revenue
    FROM core.fact_customer_month GROUP BY month
),
churned AS (
    SELECT date_trunc('month', churn_date)::date AS month, count(*) AS churned_customers,
           sum(mrr) AS churned_mrr
    FROM core.dim_customer WHERE is_churned GROUP BY 1
),
nrr AS (   -- revenue this month from customers who were billed 12 months earlier
    SELECT cur.month,
           sum(cur.revenue) / NULLIF((SELECT sum(revenue) FROM core.fact_customer_month p
                                      WHERE p.month = (cur.month - interval '12 months')::date), 0) AS nrr_12m
    FROM core.fact_customer_month cur
    WHERE EXISTS (SELECT 1 FROM core.fact_customer_month prev
                  WHERE prev.customer_id = cur.customer_id
                    AND prev.month = (cur.month - interval '12 months')::date)
    GROUP BY cur.month
)
SELECT m.month,
       b.revenue,
       b.revenue * 12                                                    AS arr_run_rate,
       b.active_customers,
       b.new_customers,
       coalesce(c.churned_customers, 0)                                  AS churned_customers,
       lag(b.active_customers) OVER w                                    AS active_at_start,
       round(coalesce(c.churned_customers, 0)::numeric / lag(b.active_customers) OVER w, 5) AS logo_churn_rate,
       round(b.revenue / b.active_customers, 2)                          AS arpa,
       round(b.revenue / lag(b.revenue) OVER w - 1, 4)                   AS revenue_mom_growth,
       round(b.revenue / lag(b.revenue, 12) OVER w - 1, 4)               AS revenue_yoy_growth,
       coalesce(c.churned_mrr, 0)                                        AS churned_mrr,
       round(n.nrr_12m, 4)                                               AS net_revenue_retention_12m
FROM months m
JOIN billed b USING (month)
LEFT JOIN churned c USING (month)
LEFT JOIN nrr n USING (month)
WINDOW w AS (ORDER BY m.month);

ALTER TABLE analytics.monthly_metrics ADD PRIMARY KEY (month);

CREATE TABLE analytics.annual_summary AS
WITH y AS (
    SELECT extract(year FROM month)::int                                AS year,
           sum(revenue)                                                  AS revenue,
           sum(new_customers)                                            AS new_customers,
           sum(churned_customers)                                        AS churned_customers,
           round(sum(churned_customers)::numeric / NULLIF(sum(active_at_start), 0), 5) AS avg_monthly_logo_churn,
           (array_agg(active_customers ORDER BY month DESC))[1]          AS active_customers_december,
           (array_agg(arr_run_rate ORDER BY month DESC))[1]              AS arr_run_rate_december,
           round(avg(arpa), 2)                                           AS avg_arpa
    FROM analytics.monthly_metrics
    GROUP BY 1
)
SELECT year, revenue, round(revenue / lag(revenue) OVER (ORDER BY year) - 1, 4) AS revenue_growth,
       new_customers, churned_customers, avg_monthly_logo_churn, active_customers_december,
       arr_run_rate_december, avg_arpa
FROM y ORDER BY year;

SELECT * FROM analytics.annual_summary;
SELECT month, revenue, active_customers, new_customers, churned_customers, logo_churn_rate, arpa,
       net_revenue_retention_12m
FROM analytics.monthly_metrics WHERE month >= '2024-01-01' ORDER BY month;
