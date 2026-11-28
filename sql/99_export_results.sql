-- =============================================================================
-- 99_export_results.sql
-- Write the key result tables to results/ as CSV (for the README, Excel or BI).
-- =============================================================================

\copy (SELECT * FROM quality.raw_profile ORDER BY source, issue) TO 'results/00_data_quality_profile.csv' WITH (FORMAT csv, HEADER true)
\copy (SELECT entity, reason, rows FROM (SELECT 'customers' AS entity, reason, count(*) AS rows FROM quality.rejected_customers GROUP BY 1, 2 UNION ALL SELECT 'transactions', reason, count(*) FROM quality.rejected_transactions GROUP BY 1, 2) x ORDER BY 1, 3 DESC) TO 'results/01_rejected_rows.csv' WITH (FORMAT csv, HEADER true)
\copy (SELECT * FROM quality.test_results ORDER BY test_name) TO 'results/02_data_tests.csv' WITH (FORMAT csv, HEADER true)
\copy (SELECT * FROM analytics.annual_summary) TO 'results/10_annual_summary.csv' WITH (FORMAT csv, HEADER true)
\copy (SELECT * FROM analytics.monthly_metrics ORDER BY month) TO 'results/10_monthly_metrics.csv' WITH (FORMAT csv, HEADER true)
\copy (SELECT * FROM analytics.v_cohort_retention_pivot) TO 'results/11_cohort_retention.csv' WITH (FORMAT csv, HEADER true)
\copy (SELECT * FROM analytics.churn_by_attribute ORDER BY attribute, value) TO 'results/12_churn_by_attribute.csv' WITH (FORMAT csv, HEADER true)
\copy (SELECT * FROM analytics.survival_curve ORDER BY usage_band, months_since_signup) TO 'results/13_survival_curve.csv' WITH (FORMAT csv, HEADER true)
\copy (SELECT * FROM analytics.churn_model_evaluation) TO 'results/14_churn_model_evaluation.csv' WITH (FORMAT csv, HEADER true)
\copy (SELECT * FROM analytics.churn_risk_current ORDER BY churn_prob_6m DESC, mrr DESC) TO 'results/14_churn_risk_scores.csv' WITH (FORMAT csv, HEADER true)
\copy (SELECT * FROM analytics.v_rfm_segments) TO 'results/15_rfm_segments.csv' WITH (FORMAT csv, HEADER true)
\copy (SELECT * FROM analytics.v_profitability_by_plan) TO 'results/16_profitability_by_plan.csv' WITH (FORMAT csv, HEADER true)
\copy (SELECT * FROM analytics.v_ltv_to_cac) TO 'results/16_ltv_to_cac.csv' WITH (FORMAT csv, HEADER true)
\copy (SELECT * FROM analytics.profitability_sensitivity) TO 'results/16_profitability_sensitivity.csv' WITH (FORMAT csv, HEADER true)
\copy (SELECT * FROM analytics.v_forecast_accuracy) TO 'results/17_forecast_accuracy.csv' WITH (FORMAT csv, HEADER true)
\copy (SELECT * FROM analytics.forecast_2025 ORDER BY method, month) TO 'results/17_forecast_2025.csv' WITH (FORMAT csv, HEADER true)
\copy (SELECT * FROM analytics.underpriced_accounts) TO 'results/18_underpriced_accounts.csv' WITH (FORMAT csv, HEADER true)
\copy (SELECT area, metric, value FROM analytics.v_executive_scorecard) TO 'results/19_executive_scorecard.csv' WITH (FORMAT csv, HEADER true)
