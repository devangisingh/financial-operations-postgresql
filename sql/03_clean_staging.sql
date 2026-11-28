-- =============================================================================
-- 03_clean_staging.sql
-- Type, standardise and de-duplicate. Nothing is silently dropped: every row
-- that does not make it to staging is written to quality.rejected_* with a reason.
-- =============================================================================

-- ---------------------------------------------------------------------------
-- Reusable parsing functions
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION staging.parse_date(v text) RETURNS date
LANGUAGE sql IMMUTABLE AS $$
    SELECT CASE
        WHEN v IS NULL OR trim(v) IN ('', 'NULL', 'N/A', 'null', 'n/a') THEN NULL
        WHEN trim(v) ~ '^\d{4}-\d{2}-\d{2}( \d{2}:\d{2}:\d{2})?$' THEN to_date(left(trim(v), 10), 'YYYY-MM-DD')
        WHEN trim(v) ~ '^\d{2}/\d{2}/\d{4}$'                      THEN to_date(trim(v), 'DD/MM/YYYY')  -- UK system
        WHEN trim(v) ~ '^[A-Za-z]{3} \d{2}, \d{4}$'               THEN to_date(trim(v), 'Mon DD, YYYY')
    END
$$;

CREATE OR REPLACE FUNCTION staging.parse_money(v text) RETURNS numeric
LANGUAGE sql IMMUTABLE AS $$
    SELECT NULLIF(regexp_replace(coalesce(v, ''), '[$,\s]', '', 'g'), '')::numeric(12, 2)
$$;

CREATE OR REPLACE FUNCTION staging.parse_int(v text) RETURNS integer
LANGUAGE sql IMMUTABLE AS $$
    SELECT CASE WHEN trim(v) ~ '^-?\d+(\.0+)?$' THEN trim(v)::numeric::integer END
$$;

-- ---------------------------------------------------------------------------
-- Label standardisation: one mapping table, easy to review and extend
-- ---------------------------------------------------------------------------
CREATE TABLE staging.label_map (
    field       text NOT NULL,
    raw_value   text NOT NULL,      -- lower-case, trimmed
    clean_value text NOT NULL,
    PRIMARY KEY (field, raw_value)
);

INSERT INTO staging.label_map VALUES
    ('segment', 'enterprise', 'Enterprise'), ('segment', 'mid-market', 'Mid-Market'),
    ('segment', 'mid market', 'Mid-Market'), ('segment', 'midmarket', 'Mid-Market'),
    ('segment', 'small business', 'Small Business'), ('segment', 'smb', 'Small Business'),
    ('segment', 'small biz', 'Small Business'), ('segment', 'startup', 'Startup'), ('segment', 'start-up', 'Startup'),
    ('industry', 'technology', 'Technology'), ('industry', 'tech', 'Technology'),
    ('industry', 'healthcare', 'Healthcare'), ('industry', 'health care', 'Healthcare'),
    ('industry', 'finance', 'Finance'), ('industry', 'financial services', 'Finance'),
    ('industry', 'retail', 'Retail'), ('industry', 'manufacturing', 'Manufacturing'),
    ('industry', 'education', 'Education'), ('industry', 'real estate', 'Real Estate'), ('industry', 'other', 'Other'),
    ('country', 'usa', 'USA'), ('country', 'us', 'USA'), ('country', 'united states', 'USA'), ('country', 'u.s.a.', 'USA'),
    ('country', 'uk', 'UK'), ('country', 'united kingdom', 'UK'), ('country', 'gb', 'UK'),
    ('country', 'canada', 'Canada'), ('country', 'ca', 'Canada'), ('country', 'germany', 'Germany'), ('country', 'de', 'Germany'),
    ('country', 'france', 'France'), ('country', 'australia', 'Australia'), ('country', 'other', 'Other'),
    ('plan', 'basic', 'Basic'), ('plan', 'professional', 'Professional'), ('plan', 'business', 'Business'),
    ('plan', 'enterprise', 'Enterprise'),
    ('payment_method', 'credit card', 'Credit Card'), ('payment_method', 'creditcard', 'Credit Card'),
    ('payment_method', 'cc', 'Credit Card'), ('payment_method', 'ach', 'ACH'),
    ('payment_method', 'bank transfer (ach)', 'ACH'), ('payment_method', 'wire transfer', 'Wire Transfer'),
    ('payment_method', 'wire', 'Wire Transfer'), ('payment_method', 'paypal', 'PayPal'), ('payment_method', 'pay pal', 'PayPal');

CREATE OR REPLACE FUNCTION staging.std(p_field text, v text) RETURNS text
LANGUAGE sql STABLE AS $$
    SELECT clean_value FROM staging.label_map WHERE field = p_field AND raw_value = lower(trim(v))
$$;

-- Official price list, used to fill missing MRR
CREATE TABLE staging.plan_price (plan text PRIMARY KEY, list_price numeric(10, 2) NOT NULL, tier int NOT NULL);
INSERT INTO staging.plan_price VALUES ('Basic', 49, 1), ('Professional', 149, 2), ('Business', 399, 3), ('Enterprise', 999, 4);

-- ---------------------------------------------------------------------------
-- Customers
-- ---------------------------------------------------------------------------
CREATE TABLE staging.customers_typed AS
SELECT
    upper(trim(customer_id))                          AS customer_id,
    staging.parse_date(signup_date)                   AS signup_date,
    staging.std('segment', segment)                   AS segment,
    staging.std('industry', industry)                 AS industry,
    staging.std('country', country)                   AS country,
    staging.std('plan', plan)                         AS plan,
    staging.parse_money(mrr)                          AS mrr_reported,
    staging.parse_int(contract_length_months)         AS contract_length_months,
    staging.parse_int(seats)                          AS seats,
    staging.parse_int(support_tickets_monthly)        AS support_tickets_monthly,
    staging.parse_int(usage_score)                    AS usage_score,
    staging.parse_int(nps_score)                      AS nps_score,
    staging.parse_date(churn_date)                    AS churn_date,
    record_updated_at::timestamp                      AS record_updated_at,
    raw                                               AS raw_record
FROM raw.customers AS raw;

-- Keep the latest version of each customer; the rest go to quality with a reason
CREATE TABLE staging.customers_ranked AS
SELECT *, row_number() OVER (PARTITION BY customer_id ORDER BY record_updated_at DESC) AS version_rank
FROM staging.customers_typed;

CREATE TABLE quality.rejected_customers AS
SELECT customer_id,
       CASE WHEN version_rank > 1 AND raw_record::text IN
                 (SELECT raw_record::text FROM staging.customers_ranked WHERE version_rank = 1)
            THEN 'exact duplicate row'
            ELSE 'older version superseded' END AS reason,
       raw_record::text AS raw_record
FROM staging.customers_ranked
WHERE version_rank > 1;

INSERT INTO quality.rejected_customers
SELECT customer_id, 'failed parsing or unmapped label', raw_record::text
FROM staging.customers_ranked
WHERE version_rank = 1
  AND (signup_date IS NULL OR segment IS NULL OR industry IS NULL OR country IS NULL OR plan IS NULL);

CREATE TABLE staging.customers AS
SELECT r.customer_id, r.signup_date, r.segment, r.industry, r.country, r.plan,
       coalesce(r.mrr_reported, p.list_price)  AS mrr,
       (r.mrr_reported IS NULL)                AS mrr_imputed,
       r.contract_length_months, r.seats, r.support_tickets_monthly,
       r.usage_score, r.nps_score, r.churn_date, r.record_updated_at
FROM staging.customers_ranked r
JOIN staging.plan_price p USING (plan)
WHERE r.version_rank = 1
  AND r.signup_date IS NOT NULL AND r.segment IS NOT NULL AND r.industry IS NOT NULL AND r.country IS NOT NULL;

-- ---------------------------------------------------------------------------
-- Transactions
-- ---------------------------------------------------------------------------
CREATE TABLE staging.transactions_typed AS
SELECT DISTINCT ON (trim(txn_id))                        -- removes the double-loaded batch
    trim(txn_id)                         AS txn_id,
    upper(trim(customer_ref))            AS customer_id,
    staging.parse_date(txn_date)         AS txn_date,
    staging.parse_money(amount)          AS amount,
    upper(trim(currency))                AS currency,
    initcap(trim(txn_type))              AS txn_type,
    initcap(trim(status))                AS status,
    staging.std('payment_method', payment_method) AS payment_method,
    source_file
FROM raw.transactions
ORDER BY trim(txn_id), source_file;

CREATE TABLE quality.rejected_transactions AS
SELECT txn_id, customer_id, txn_date, amount,
       CASE WHEN status <> 'Completed'                                      THEN 'payment not completed (' || status || ')'
            WHEN customer_id NOT IN (SELECT customer_id FROM staging.customers) THEN 'unknown customer (test or orphan)'
            WHEN txn_date IS NULL OR amount IS NULL OR amount <= 0           THEN 'unparseable date or amount'
            WHEN currency <> 'USD'                                           THEN 'unexpected currency'
       END AS reason
FROM staging.transactions_typed
WHERE status <> 'Completed'
   OR customer_id NOT IN (SELECT customer_id FROM staging.customers)
   OR txn_date IS NULL OR amount IS NULL OR amount <= 0 OR currency <> 'USD';

INSERT INTO quality.rejected_transactions
SELECT trim(txn_id), upper(trim(customer_ref)), staging.parse_date(txn_date), staging.parse_money(amount),
       'duplicate row (batch loaded twice)'
FROM (SELECT *, row_number() OVER (PARTITION BY trim(txn_id) ORDER BY source_file) AS rn FROM raw.transactions) d
WHERE rn > 1;

CREATE TABLE staging.transactions AS
SELECT t.*
FROM staging.transactions_typed t
WHERE NOT EXISTS (SELECT 1 FROM quality.rejected_transactions r
                  WHERE r.txn_id = t.txn_id AND r.reason NOT LIKE 'duplicate%');

-- Summary of what cleaning did
SELECT 'customers' AS entity, reason, count(*) AS rows FROM quality.rejected_customers GROUP BY 1, 2
UNION ALL
SELECT 'transactions', reason, count(*) FROM quality.rejected_transactions GROUP BY 1, 2
ORDER BY 1, 3 DESC;
