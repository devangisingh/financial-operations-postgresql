-- =============================================================================
-- 01_load_raw.sql
-- Load the three source files exactly as delivered. Every column is text so a
-- bad value never stops the load; typing happens in staging.
-- Run psql from the repository root so the relative paths resolve.
-- =============================================================================

CREATE TABLE raw.customers (
    customer_id             text,
    signup_date             text,
    segment                 text,
    industry                text,
    country                 text,
    plan                    text,
    mrr                     text,
    contract_length_months  text,
    seats                   text,
    support_tickets_monthly text,
    usage_score             text,
    nps_score               text,
    churn_date              text,
    record_updated_at       text
);

CREATE TABLE raw.transactions (
    txn_id         text,
    customer_ref   text,
    txn_date       text,
    amount         text,
    currency       text,
    txn_type       text,
    status         text,
    payment_method text,
    source_file    text
);

CREATE TABLE raw.control_totals (
    metric text,
    value  text
);

\copy raw.customers      FROM 'data/raw/customers_raw.csv'    WITH (FORMAT csv, HEADER true)
\copy raw.transactions   FROM 'data/raw/transactions_raw.csv' WITH (FORMAT csv, HEADER true)
\copy raw.control_totals FROM 'data/raw/control_totals.csv'   WITH (FORMAT csv, HEADER true)

SELECT 'raw.customers' AS table_name, count(*) AS rows FROM raw.customers
UNION ALL SELECT 'raw.transactions', count(*) FROM raw.transactions
UNION ALL SELECT 'raw.control_totals', count(*) FROM raw.control_totals;
