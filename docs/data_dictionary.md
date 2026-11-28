# Data dictionary

## Source files (`data/raw/`)

### customers_raw.csv (CRM export, 5,070 rows)
| Column | Raw content | Cleaned to |
|---|---|---|
| customer_id | `CUST_000001`, sometimes lower-case or padded | `text`, upper-case, trimmed |
| signup_date | `YYYY-MM-DD`, `DD/MM/YYYY` or `Mon DD, YYYY` | `date` |
| segment | Enterprise, Mid-Market, Small Business, Startup, plus variants (`SMB`, `start-up`) | 4 standard values |
| industry | 8 industries plus variants (`Tech`, `Health Care`) | 8 standard values |
| country | USA, UK, Canada, Germany, France, Australia, Other, plus variants (`US`, `GB`, `DE`) | 7 standard values |
| plan | Basic, Professional, Business, Enterprise in mixed case | 4 standard values |
| mrr | `149`, `$149.00`, `149.0` or blank | `numeric`; blank filled from plan price (`mrr_imputed`) |
| contract_length_months | 1, 12, 24, 36 | `int` |
| seats | Number of users | `int` |
| support_tickets_monthly | Average tickets per month | `int` |
| usage_score | 0 to 100, sometimes blank | `int`, NULL if blank |
| nps_score | -100 to 100, sometimes `N/A` | `int`, NULL if `N/A` |
| churn_date | Date, or blank / `NULL` / `N/A` if active | `date` |
| record_updated_at | Export timestamp; older versions exist for some customers | used to keep the latest version |

### transactions_raw.csv (billing export, 138,772 rows)
| Column | Raw content | Cleaned to |
|---|---|---|
| txn_id | `CUST_000001_TXN_0001`; failed attempts end in `_F1` | `payment_id` |
| customer_ref | Customer id, sometimes lower-case or padded; `TEST_ACCOUNT` for tests | `customer_id` |
| txn_date | ISO, ISO with time, or `DD/MM/YYYY` | `date` |
| amount | `149.23`, `$149.23`, `1,099.50` | `numeric(12,2)` |
| currency | `USD` or `usd` | checked, all USD |
| txn_type | New (first payment) or Subscription | `payment_type` |
| status | Completed or Failed, mixed case | only Completed kept |
| payment_method | Credit Card, ACH, Wire Transfer, PayPal, plus variants | 4 standard values |
| source_file | Billing export file name | used to identify the double-loaded batch |

### control_totals.csv
Finance's ledger totals the cleaned data must match: customers, churned customers, completed transactions, total revenue, 2024 revenue.

## Core model (`core` schema)

| Table | Grain | Key columns |
|---|---|---|
| dim_date | One row per day, 2020 to 2025 | date_key, year, quarter, month, month_start, is_weekend |
| dim_plan | One row per plan | plan, list_price, tier |
| dim_customer | One row per customer | customer_id, signup_date, cohort_month, segment, plan, mrr, seats, usage_score, nps_score, churn_date, is_churned |
| fact_payment | One row per completed payment | payment_id, customer_id, payment_date, payment_month, amount, payment_type, payment_method |
| fact_customer_month | One row per customer per billed month | customer_id, month, revenue, is_first_month, months_since_signup |
| assumptions | One row per business assumption | name, value, description |

## Analysis objects (`analytics` schema)

| Object | Script | Contents |
|---|---|---|
| monthly_metrics | 10 | Revenue, ARR, active/new/churned customers, logo churn, ARPA, growth, NRR |
| annual_summary | 10 | Yearly roll-up |
| cohort_retention, v_cohort_retention_pivot | 11 | Logo and revenue retention by quarterly cohort |
| churn_by_attribute, v_churn_driver_strength | 12 | 24-month churn rate with 95% intervals by attribute |
| survival_curve, v_survival_milestones | 13 | Kaplan-Meier survival by usage band |
| churn_train, churn_risk_table, churn_test, churn_model_evaluation, v_churn_calibration, churn_risk_current | 14 | Snapshots, scoring table, test metrics, current risk scores |
| rfm, v_rfm_segments | 15 | Subscription RFM scores, segments and actions |
| customer_economics, customer_clv, v_profitability_by_plan, v_profitability_by_segment, v_ltv_to_cac, profitability_sensitivity | 16 | Unit economics and lifetime value |
| forecast(), forecast_backtest, v_forecast_accuracy, forecast_2025, v_forecast_2025_summary | 17 | Forecast function, backtest, 2025 forecast |
| v_segment_plan_mix, underpriced_accounts, v_pricing_summary | 18 | Pricing analysis |
| v_executive_scorecard | 19 | Every headline number in one view |

## Quality objects (`quality` schema)

| Table | Contents |
|---|---|
| raw_profile | Every issue found in the source files, with row counts and examples |
| rejected_customers | Customer rows not loaded, with reason |
| rejected_transactions | Transaction rows not loaded, with reason |
| test_results | Outcome of every data test |
