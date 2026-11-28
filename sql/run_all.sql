-- =============================================================================
-- run_all.sql: build everything from the raw files, in order.
-- From the repository root:
--     psql -d finops -f sql/run_all.sql
-- Stops at the first error (including a failed data test).
-- =============================================================================
\set ON_ERROR_STOP on
\timing off
\pset pager off

\echo '>> 00 schemas'
\i sql/00_create_schemas.sql
\echo '>> 01 load raw files'
\i sql/01_load_raw.sql
\echo '>> 02 profile raw data'
\i sql/02_profile_raw.sql
\echo '>> 03 clean into staging'
\i sql/03_clean_staging.sql
\echo '>> 04 build core star schema'
\i sql/04_core_model.sql
\echo '>> 05 data tests'
\i sql/05_data_tests.sql

\echo '>> 10 SaaS metrics'
\i sql/analysis/10_saas_metrics.sql
\echo '>> 11 cohort retention'
\i sql/analysis/11_cohort_retention.sql
\echo '>> 12 churn drivers'
\i sql/analysis/12_churn_drivers.sql
\echo '>> 13 survival curves'
\i sql/analysis/13_survival_curve.sql
\echo '>> 14 churn risk scoring'
\i sql/analysis/14_churn_risk_scoring.sql
\echo '>> 15 RFM segmentation'
\i sql/analysis/15_rfm_segmentation.sql
\echo '>> 16 unit economics'
\i sql/analysis/16_unit_economics.sql
\echo '>> 17 revenue forecast'
\i sql/analysis/17_revenue_forecast.sql
\echo '>> 18 pricing opportunity'
\i sql/analysis/18_pricing_opportunity.sql
\echo '>> 19 executive scorecard'
\i sql/analysis/19_executive_scorecard.sql

\echo '>> 99 export results'
\i sql/99_export_results.sql
\echo '>> Done'
