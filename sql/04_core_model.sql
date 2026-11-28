-- =============================================================================
-- 04_core_model.sql
-- Star schema with keys, constraints and indexes.
--   dim_date, dim_plan, dim_customer, fact_payment, fact_customer_month
-- =============================================================================

CREATE TABLE core.dim_date AS
SELECT d::date                                  AS date_key,
       extract(year FROM d)::int                AS year,
       extract(quarter FROM d)::int             AS quarter,
       extract(month FROM d)::int               AS month,
       to_char(d, 'Mon')                        AS month_name,
       date_trunc('month', d)::date             AS month_start,
       (date_trunc('month', d) + interval '1 month - 1 day')::date AS month_end,
       extract(isodow FROM d)::int              AS iso_weekday,
       (extract(isodow FROM d) >= 6)            AS is_weekend
FROM generate_series(date '2020-01-01', date '2025-12-31', interval '1 day') AS d;
ALTER TABLE core.dim_date ADD PRIMARY KEY (date_key);

CREATE TABLE core.dim_plan AS SELECT plan, list_price, tier FROM staging.plan_price;
ALTER TABLE core.dim_plan ADD PRIMARY KEY (plan);

CREATE TABLE core.dim_customer (
    customer_id             text PRIMARY KEY,
    signup_date             date NOT NULL REFERENCES core.dim_date,
    cohort_month            date NOT NULL,
    segment                 text NOT NULL CHECK (segment IN ('Enterprise', 'Mid-Market', 'Small Business', 'Startup')),
    industry                text NOT NULL,
    country                 text NOT NULL,
    plan                    text NOT NULL REFERENCES core.dim_plan,
    mrr                     numeric(10, 2) NOT NULL CHECK (mrr > 0),
    mrr_imputed             boolean NOT NULL,
    contract_length_months  int  NOT NULL CHECK (contract_length_months IN (1, 12, 24, 36)),
    seats                   int  NOT NULL CHECK (seats > 0),
    support_tickets_monthly int  NOT NULL CHECK (support_tickets_monthly >= 0),
    usage_score             int  CHECK (usage_score BETWEEN 0 AND 100),
    nps_score               int  CHECK (nps_score BETWEEN -100 AND 100),
    churn_date              date REFERENCES core.dim_date,
    is_churned              boolean NOT NULL,
    CHECK (churn_date IS NULL OR churn_date > signup_date)
);

INSERT INTO core.dim_customer
SELECT customer_id, signup_date, date_trunc('month', signup_date)::date, segment, industry, country, plan,
       mrr, mrr_imputed, contract_length_months, seats, support_tickets_monthly, usage_score, nps_score,
       churn_date, churn_date IS NOT NULL
FROM staging.customers;

CREATE TABLE core.fact_payment (
    payment_id     text PRIMARY KEY,
    customer_id    text NOT NULL REFERENCES core.dim_customer,
    payment_date   date NOT NULL REFERENCES core.dim_date,
    payment_month  date NOT NULL,
    amount         numeric(12, 2) NOT NULL CHECK (amount > 0),
    payment_type   text NOT NULL CHECK (payment_type IN ('New', 'Subscription')),
    payment_method text NOT NULL
);

INSERT INTO core.fact_payment
SELECT txn_id, customer_id, txn_date, date_trunc('month', txn_date)::date, amount, txn_type, payment_method
FROM staging.transactions;

CREATE INDEX ON core.fact_payment (customer_id, payment_date);
CREATE INDEX ON core.fact_payment (payment_month);

-- One row per customer per billed month: the grain most SaaS metrics need
CREATE TABLE core.fact_customer_month AS
SELECT p.customer_id,
       p.payment_month                                         AS month,
       sum(p.amount)                                           AS revenue,
       (p.payment_month = c.cohort_month)                      AS is_first_month,
       ((extract(year FROM age(p.payment_month, c.cohort_month)) * 12
         + extract(month FROM age(p.payment_month, c.cohort_month)))::int) AS months_since_signup
FROM core.fact_payment p
JOIN core.dim_customer c USING (customer_id)
GROUP BY p.customer_id, p.payment_month, c.cohort_month;
ALTER TABLE core.fact_customer_month ADD PRIMARY KEY (customer_id, month);

ANALYZE core.dim_customer;
ANALYZE core.fact_payment;
ANALYZE core.fact_customer_month;

SELECT 'core.dim_customer' AS table_name, count(*) AS rows FROM core.dim_customer
UNION ALL SELECT 'core.fact_payment', count(*) FROM core.fact_payment
UNION ALL SELECT 'core.fact_customer_month', count(*) FROM core.fact_customer_month;
