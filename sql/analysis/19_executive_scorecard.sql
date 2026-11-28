-- =============================================================================
-- 19_executive_scorecard.sql
-- One view with every headline number, so a dashboard (Power BI, Tableau,
-- Metabase) or the README can read a single source of truth.
-- =============================================================================

CREATE VIEW analytics.v_executive_scorecard AS
SELECT 1 AS sort, 'Revenue' AS area, 'Revenue 2024' AS metric,
       to_char(revenue, 'FM$999,999,999') AS value FROM analytics.annual_summary WHERE year = 2024
UNION ALL SELECT 2, 'Revenue', 'Revenue growth 2024', to_char(100 * revenue_growth, 'FM990.0"%"')
FROM analytics.annual_summary WHERE year = 2024
UNION ALL SELECT 3, 'Revenue', 'ARR run-rate (Dec 2024)', to_char(arr_run_rate, 'FM$999,999,999')
FROM analytics.monthly_metrics WHERE month = '2024-12-01'
UNION ALL SELECT 4, 'Revenue', 'Net revenue retention, 12 months (Dec 2024)',
       to_char(100 * net_revenue_retention_12m, 'FM990.0"%"') FROM analytics.monthly_metrics WHERE month = '2024-12-01'
UNION ALL SELECT 5, 'Customers', 'Active customers (Dec 2024)', active_customers::text
FROM analytics.monthly_metrics WHERE month = '2024-12-01'
UNION ALL SELECT 6, 'Customers', 'Average monthly logo churn 2024', to_char(100 * avg_monthly_logo_churn, 'FM0.00"%"')
FROM analytics.annual_summary WHERE year = 2024
UNION ALL SELECT 7, 'Customers', 'Median logo retention at 24 months',
       to_char(100 * percentile_cont(0.5) WITHIN GROUP (ORDER BY logo_retention), 'FM990.0"%"')
FROM analytics.cohort_retention WHERE months_since_signup = 24
UNION ALL SELECT 8, 'Churn', 'Churn events after month 24', churn_events_after_month_24::text
FROM analytics.v_survival_milestones WHERE usage_band = 'All customers'
UNION ALL SELECT 9, 'Churn', 'Risk model ROC AUC (out-of-time test)', value::text
FROM analytics.churn_model_evaluation WHERE metric = 'ROC AUC (scoring table)'
UNION ALL SELECT 10, 'Churn', 'Expected MRR lost to churn, H1 2025', to_char(sum(expected_mrr_loss), 'FM$999,999')
FROM analytics.churn_risk_current
UNION ALL SELECT 11, 'Forecast', 'Revenue forecast 2025 (trend)', to_char(revenue_2025, 'FM$999,999,999')
FROM analytics.v_forecast_2025_summary WHERE method LIKE 'Trend%'
UNION ALL SELECT 12, 'Forecast', 'Backtest error (MAPE)', to_char(mape_pct, 'FM990.00"%"')
FROM analytics.v_forecast_accuracy WHERE method LIKE 'Trend%'
UNION ALL SELECT 13, 'Profit', 'Basic plan lifetime contribution',
       CASE WHEN contribution < 0 THEN '-' ELSE '' END || to_char(abs(contribution), 'FM$999,999,990')
FROM analytics.v_profitability_by_plan WHERE plan = 'Basic'
UNION ALL SELECT 14, 'Profit', 'Basic customers who never repay CAC', to_char(100 * share_unprofitable, 'FM990"%"')
FROM analytics.v_profitability_by_plan WHERE plan = 'Basic'
UNION ALL SELECT 15, 'Pricing', 'Large teams (50+ seats) on low plans', large_teams_on_low_plans::text
FROM analytics.v_pricing_summary
UNION ALL SELECT 16, 'Pricing', 'MRR uplift if moved to Business plan', to_char(mrr_uplift_full, 'FM$999,999')
FROM analytics.v_pricing_summary
ORDER BY sort;

SELECT area, metric, value FROM analytics.v_executive_scorecard;
