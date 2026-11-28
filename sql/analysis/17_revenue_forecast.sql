-- =============================================================================
-- 17_revenue_forecast.sql
-- Q: What revenue should we plan for in 2025?
-- Two methods, both in SQL, tested on three past years before being trusted:
--   * Trend: least-squares line through the last 24 months (REGR_SLOPE / REGR_INTERCEPT)
--   * Driver-based: customers(t+1) = customers(t) * (1 - churn rate) + new customers,
--     revenue = customers x ARPA (ARPA on its own 24-month trend). Recursive CTE.
-- =============================================================================

CREATE OR REPLACE FUNCTION analytics.forecast(p_origin date, p_horizon int DEFAULT 12)
RETURNS TABLE (method text, month date, forecast numeric)
LANGUAGE sql STABLE AS $$
    WITH RECURSIVE hist AS (
        SELECT month, revenue, active_customers, new_customers, churned_customers, active_at_start, arpa,
               row_number() OVER (ORDER BY month) AS t
        FROM analytics.monthly_metrics WHERE month <= p_origin
    ),
    last24 AS (SELECT * FROM hist WHERE month > (p_origin - interval '24 months')::date),
    last12 AS (SELECT * FROM hist WHERE month > (p_origin - interval '12 months')::date),
    params AS (
        SELECT regr_slope(l.revenue, l.t)::numeric      AS rev_slope,
               regr_intercept(l.revenue, l.t)::numeric  AS rev_intercept,
               regr_slope(l.arpa, l.t)::numeric         AS arpa_slope,
               regr_intercept(l.arpa, l.t)::numeric     AS arpa_intercept,
               max(l.t)                         AS t0,
               (SELECT avg(new_customers) FROM last12)                                        AS new_per_month,
               (SELECT sum(churned_customers)::numeric / sum(active_at_start) FROM last12)    AS churn_rate,
               (SELECT active_customers FROM hist ORDER BY month DESC LIMIT 1)                AS active0
        FROM last24 l
    ),
    driver AS (
        SELECT 1 AS h, p.active0 * (1 - p.churn_rate) + p.new_per_month AS active FROM params p
        UNION ALL
        SELECT d.h + 1, d.active * (1 - p.churn_rate) + p.new_per_month FROM driver d, params p WHERE d.h < p_horizon
    )
    SELECT 'Trend (24-month linear)', (p_origin + make_interval(months => h))::date,
           round(p.rev_intercept + p.rev_slope * (p.t0 + h), 2)
    FROM params p, generate_series(1, p_horizon) h
    UNION ALL
    SELECT 'Driver-based (customers x ARPA)', (p_origin + make_interval(months => d.h))::date,
           round(d.active * (p.arpa_intercept + p.arpa_slope * (p.t0 + d.h)), 2)
    FROM driver d, params p
    UNION ALL
    SELECT 'Naive (last month repeated)', (p_origin + make_interval(months => h))::date,
           (SELECT revenue FROM hist ORDER BY month DESC LIMIT 1)
    FROM generate_series(1, p_horizon) h
$$;

-- Backtest: forecasts made at three past dates vs what happened
CREATE TABLE analytics.forecast_backtest AS
SELECT o.origin, f.method, f.month, f.forecast, m.revenue AS actual,
       round(abs(f.forecast - m.revenue) / m.revenue, 5) AS ape,
       round((f.forecast - m.revenue) / m.revenue, 5)    AS pct_error
FROM (VALUES (date '2022-12-01'), (date '2023-06-01'), (date '2023-12-01')) o(origin)
CROSS JOIN LATERAL analytics.forecast(o.origin) f
JOIN analytics.monthly_metrics m ON m.month = f.month;

CREATE VIEW analytics.v_forecast_accuracy AS
SELECT method, round(100 * avg(ape), 2) AS mape_pct, round(100 * avg(pct_error), 2) AS bias_pct,
       round(100 * max(ape), 2) AS worst_month_error_pct, count(*) AS months_tested
FROM analytics.forecast_backtest GROUP BY method ORDER BY mape_pct;

-- The 2025 forecast
CREATE TABLE analytics.forecast_2025 AS
SELECT * FROM analytics.forecast(date '2024-12-01');

CREATE VIEW analytics.v_forecast_2025_summary AS
SELECT method, round(sum(forecast)) AS revenue_2025,
       round(max(forecast) FILTER (WHERE month = '2025-12-01')) AS december_2025,
       round(sum(forecast) / (SELECT sum(revenue) FROM analytics.monthly_metrics
                              WHERE month >= '2024-01-01') - 1, 4) AS growth_vs_2024
FROM analytics.forecast_2025 GROUP BY method ORDER BY method;

SELECT * FROM analytics.v_forecast_accuracy;
SELECT * FROM analytics.v_forecast_2025_summary;
