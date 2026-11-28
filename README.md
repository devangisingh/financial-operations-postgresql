# Financial Operations Analytics in SQL

An end-to-end PostgreSQL project for a B2B SaaS company. Messy source files go in, get cleaned and tested, and come out as a data model that feeds revenue, churn, cohort, profitability and forecasting analysis, all written in SQL. One command rebuilds the lot in about 10 seconds.

## Why I built this

I first did this analysis in Python ([financial-operations-analytics](https://github.com/devangisingh/financial-operations-analytics)). Most analyst roles I'm applying for put SQL first, so I rebuilt it from scratch in PostgreSQL, this time starting from the kind of messy exports you actually get from a CRM and a billing system. Cleaning that data, proving it reconciles, and then answering business questions on top of it is most of what I did with test data in my performance analytics work at L&T. Here I'm doing it for a finance team instead of a lab.

## The business questions

1. How fast is the business growing, and how much revenue does it keep?
2. Who churns, when, and who is likely to churn next?
3. Which customers and plans make money after support and acquisition costs?
4. How much revenue should we plan for in 2025?
5. Are we pricing large customers correctly?

## Pipeline

```mermaid
flowchart LR
    A[customers_raw.csv<br/>transactions_raw.csv<br/>control_totals.csv] -->|01 load as text| B[(raw)]
    B -->|02 profile| Q[(quality)]
    B -->|03 type, standardise,<br/>de-duplicate| S[(staging)]
    S -->|rejected rows + reasons| Q
    S -->|04 star schema| C[(core)]
    C -->|05 data tests<br/>stop on failure| Q
    C -->|10-19 analysis| AN[(analytics)]
    AN -->|99 export| R[results/*.csv]
```

| Layer | Purpose |
|---|---|
| `raw` | Source files exactly as delivered, every column text so nothing fails on load |
| `staging` | Typed, standardised, de-duplicated; parsing functions and a label-mapping table |
| `core` | Star schema with primary keys, foreign keys, check constraints and indexes |
| `quality` | Profiling results, every rejected row with its reason, data test outcomes |
| `analytics` | Analysis tables and BI-ready views |

## Data model

```mermaid
erDiagram
    dim_customer ||--o{ fact_payment : pays
    dim_customer ||--o{ fact_customer_month : "billed in"
    dim_plan ||--o{ dim_customer : "subscribes to"
    dim_date ||--o{ fact_payment : "paid on"
    dim_customer {
        text customer_id PK
        date signup_date
        text segment
        text plan FK
        numeric mrr
        int seats
        int usage_score
        date churn_date
        bool is_churned
    }
    fact_payment {
        text payment_id PK
        text customer_id FK
        date payment_date FK
        numeric amount
        text payment_type
        text payment_method
    }
    fact_customer_month {
        text customer_id PK
        date month PK
        numeric revenue
        int months_since_signup
    }
    dim_plan {
        text plan PK
        numeric list_price
    }
    dim_date {
        date date_key PK
        int year
        int month
    }
```

## Step 1: what was wrong with the source data

I profiled the raw files before changing anything (`02_profile_raw.sql`). This is what turned up:

| Source | Issue | Rows |
|---|---|---|
| Customers | Exact duplicate rows | 40 |
| Customers | Older versions of 30 customers (before a plan change) | 30 |
| Customers | IDs in lower case or padded with spaces | 144 |
| Customers | Dates in three formats (`2021-03-04`, `04/03/2021`, `Mar 04, 2021`) | 1,521 |
| Customers | Labels like `SMB`, `small business`, `U.S.A.`, `GB`, ` Basic` | 1,308 |
| Customers | MRR as `$149.00` or blank | 2,013 |
| Customers | `NULL` / `N/A` text instead of an empty churn date | 883 |
| Transactions | 2023 billing batch loaded twice | 1,501 |
| Transactions | Failed payment attempts (retried later) | 2,028 |
| Transactions | Test payments from `TEST_ACCOUNT` | 25 |
| Transactions | Amounts as `$1,000.32` | 20,409 |
| Transactions | Dates as `DD/MM/YYYY` or with a timestamp | 27,588 |
| Transactions | Inconsistent payment method labels (`CC`, `Pay Pal`, `wire`) | 10,949 |

## Step 2: cleaning and testing

`03_clean_staging.sql` fixes these with reusable functions (`parse_date`, `parse_money`, `parse_int`), a reviewable label-mapping table, `ROW_NUMBER()` to keep each customer's latest record, and `DISTINCT ON` to remove the double-loaded batch. Missing MRR is filled from the official price list and flagged. **No row disappears silently:** anything excluded goes to `quality.rejected_*` with a reason.

`05_data_tests.sql` then runs 12 checks and stops the build if any fails:

| Test | Expected | Actual |
|---|---|---|
| Revenue matches finance's ledger to the cent | $35,834,169.55 | $35,834,169.55 |
| Completed payments match control total | 135,218 | 135,218 |
| Customers / churned customers match control totals | 5,000 / 656 | 5,000 / 656 |
| Every raw row is loaded or rejected with a reason | 138,772 | 138,772 |
| No payment before signup or after churn | 0 | 0 |
| First payment on signup date for every customer | 5,000 | 5,000 |
| At most one payment per customer per month | 0 | 0 |

All 12 pass (`results/02_data_tests.csv`).

## Step 3: analysis and results

### Growth (`10_saas_metrics.sql`)

| Year | Revenue | Growth | New customers | Avg monthly logo churn | Active in Dec | ARR run-rate (Dec) |
|---|---|---|---|---|---|---|
| 2020 | $1.51M | | 953 | 0.53% | 928 | $2.80M |
| 2021 | $4.37M | +189% | 982 | 0.74% | 1,797 | $5.68M |
| 2022 | $7.16M | +64% | 1,031 | 0.61% | 2,668 | $8.52M |
| 2023 | $9.99M | +39% | 1,018 | 0.46% | 3,519 | $11.29M |
| 2024 | $12.81M | +28% | 1,016 | 0.39% | 4,348 | $14.16M |

Net revenue retention is 95% (customers billed a year ago now pay 95% of what they paid then). There is no expansion revenue, so growth depends entirely on about 85 new customers a month.

### Retention and churn (`11` to `13`)
* Median logo retention is 93% at 12 months and 83% at 24 months, very stable across all 20 quarterly cohorts.
* **Usage is the only real churn driver.** 24-month churn is 28% for usage scores of 0 to 40 and 7% for 81 to 100. Contract length, NPS, plan and segment show no meaningful difference (95% intervals overlap). Germany looks higher (22%), but with more than 40 groups compared one borderline result is expected by chance.
* **Kaplan-Meier curves, written in SQL**, show survival flattening completely after month 24: zero churn events after that point.

### Churn risk scoring (`14_churn_risk_scoring.sql`)
I wanted a model a business user could read, so this one is a lookup table built in SQL: churn probabilities by usage band and tenure band, learned from 15 quarterly point-in-time snapshots (2020 to 2023) and tested on a later snapshot it never saw (June 2024, predicting H2 2024).

| Metric | Value |
|---|---|
| ROC AUC (computed with the Mann-Whitney rank formula) | **0.825** |
| AUC using usage alone | 0.623 |
| Lift in top decile | 3.5x |
| Churners caught in the top 20% | 56% |
| Predicted vs actual churners | 83.4 vs 80 |

For H1 2025, 400 high-risk customers carry $7.9K of the $22.6K expected MRR loss.

### Segmentation (`15_rfm_segmentation.sql`)
RFM adapted for subscriptions (classic recency is meaningless when everyone is billed monthly). Champions are 20% of customers and 57% of lifetime revenue. Each segment comes with a recommended action.

### Profitability (`16_unit_economics.sql`)
Costs come from one `core.assumptions` table: 80% margin, $15 per support ticket, acquisition cost from $300 to $6,000 by segment.

| Plan | Revenue | Contribution after support and acquisition | Customers who never repay CAC |
|---|---|---|---|
| Enterprise | $13.7M | $9.8M | 2% |
| Business | $13.7M | $8.1M | 9% |
| Professional | $6.0M | $1.6M | 27% |
| **Basic** | $2.4M | **-$2.0M** | **79%** |

The Basic plan loses money in all nine combinations of the sensitivity grid (margin 70% to 85%, ticket cost $10 to $25).

### Forecast (`17_revenue_forecast.sql`)
Two methods, each tested on three past years before being trusted:

| Method | Backtest error (MAPE) | 2025 revenue |
|---|---|---|
| Trend (`REGR_SLOPE` over 24 months) | 0.55% | $15.67M |
| Driver-based (recursive CTE: customers x ARPA) | 0.62% | $15.65M |
| Naive (last month repeated) | 12.80% | $14.16M |

### Pricing (`18_pricing_opportunity.sql`)
Seat count has zero correlation with price (r = 0.002). 283 active customers with 50 or more seats pay $49 or $149 a month, and 151 Enterprise-segment customers are on the $49 plan. Moving the 283 to the Business plan is worth up to $85.9K of MRR; 30% adoption among those not at high churn risk is about $292K a year.

## What I'd recommend
1. Seat-based pricing or a minimum plan for large teams, starting with the 283 accounts in `results/18_underpriced_accounts.csv`.
2. Reprice or restrict the Basic plan (self-serve support, low-cost acquisition only).
3. Watch usage in the first 24 months; that is where all churn happens.
4. Give customer success the high-risk list (`results/14_churn_risk_scores.csv`) and size the effort to the $22.6K of MRR at stake.

## SQL techniques used

| Technique | Where |
|---|---|
| Layered schemas, re-runnable build, `ON_ERROR_STOP` | `00`, `run_all.sql` |
| `\copy` bulk load, text landing tables | `01` |
| Regex profiling, `FILTER`, `string_agg` | `02` |
| SQL functions, mapping table, `ROW_NUMBER`, `DISTINCT ON`, quarantine tables | `03` |
| Primary/foreign keys, `CHECK` constraints, indexes, `generate_series` date dimension | `04` |
| Reconciliation tests in a `DO` block that raise an exception | `05` |
| `LAG`, window frames, self-join for net revenue retention | `10` |
| Cohort grid with `CROSS JOIN`, conditional pivot, `PERCENTILE_CONT` | `11` |
| `CROSS JOIN LATERAL` unpivot, Wilson confidence intervals | `12` |
| Kaplan-Meier via running `SUM(LN(...))` window | `13` |
| Set-returning function, point-in-time snapshots, Bayesian smoothing, AUC by ranks, `NTILE` | `14` |
| Generated columns, closed-form CLV, sensitivity grid with `VALUES` | `16` |
| `REGR_SLOPE` / `REGR_INTERCEPT`, `WITH RECURSIVE`, backtesting | `17` |
| `CORR`, scenario sizing | `18` |
| Single-source scorecard view for BI tools | `19` |

## How to run it

**Option 1: your own PostgreSQL (14 or newer)**
```bash
git clone https://github.com/devangisingh/financial-operations-postgresql.git
cd financial-operations-postgresql
createdb finops
psql -d finops -f sql/run_all.sql
```
On Windows, use "SQL Shell (psql)" or `psql -U postgres -d finops -f sql/run_all.sql` from the project folder. The scripts use psql commands (`\copy`, `\i`), so run them through psql rather than pgAdmin's query window.

**Option 2: Docker (nothing to install but Docker)**
```bash
docker compose up -d
docker compose exec db psql -U postgres -d finops -f sql/run_all.sql
```

Then explore, for example `SELECT * FROM analytics.v_executive_scorecard;`, or connect Power BI, Tableau or Metabase to the `analytics` views.

## Repository

```
financial-operations-postgresql/
├── data/raw/                 # customers_raw.csv, transactions_raw.csv, control_totals.csv
├── sql/
│   ├── run_all.sql           # builds everything in order
│   ├── 00_create_schemas.sql ... 05_data_tests.sql
│   ├── analysis/10_saas_metrics.sql ... 19_executive_scorecard.sql
│   └── 99_export_results.sql
├── results/                  # CSV output of every analysis
├── docs/data_dictionary.md
├── docs/methodology.md
├── scripts/make_raw_data.py  # how the messy source files were produced
└── docker-compose.yml
```

## About the data
The data is synthetic: 5,000 customers of a fictional SaaS company, 2020 to 2024. The clean version comes from my Python project ([financial-operations-analytics](https://github.com/devangisingh/financial-operations-analytics)). `scripts/make_raw_data.py` documents exactly how it was turned into realistic messy exports, and the data tests prove the SQL cleaning recovers the original totals to the cent. Patterns such as "no churn after month 24" are properties of the simulation.

## Credits
The business brief comes from the Financial Operations Analytics capstone in Dr. Ashok Kumar Sharma's data analytics course.

## About me
I'm Devangi Singh, a performance and data analyst at L&T Technology Services moving into business data analytics. I hold a Post Graduate Certification in Business Analytics from IIM Tiruchirappalli.

[LinkedIn](https://www.linkedin.com/in/devangi-singh-b53743181) · [GitHub](https://github.com/devangisingh)

## License
MIT. See `LICENSE`.
