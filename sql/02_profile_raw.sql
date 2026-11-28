-- =============================================================================
-- 02_profile_raw.sql
-- Find every problem before fixing anything. Results land in quality.raw_profile
-- so the README and reviewers can see exactly what was wrong with the source.
-- =============================================================================

CREATE TABLE quality.raw_profile AS
WITH c AS (SELECT * FROM raw.customers),
     t AS (SELECT * FROM raw.transactions)
SELECT 'customers' AS source, 'Exact duplicate rows' AS issue,
       (SELECT count(*) - count(DISTINCT c::text) FROM c) AS rows_affected,
       NULL::text AS example
UNION ALL
SELECT 'customers', 'Customer id not upper-case or has spaces',
       count(*) FILTER (WHERE customer_id <> upper(trim(customer_id))),
       min(customer_id) FILTER (WHERE customer_id <> upper(trim(customer_id)))
FROM c
UNION ALL
SELECT 'customers', 'Same customer appears with different versions',
       (SELECT count(*) FROM (SELECT upper(trim(customer_id)) FROM c
                              GROUP BY 1 HAVING count(DISTINCT record_updated_at) > 1) x),
       NULL
UNION ALL
SELECT 'customers', 'Signup date not in ISO format (YYYY-MM-DD)',
       count(*) FILTER (WHERE signup_date !~ '^\d{4}-\d{2}-\d{2}$'),
       min(signup_date) FILTER (WHERE signup_date ~ '^[A-Za-z]')
FROM c
UNION ALL
SELECT 'customers', 'Non-standard segment label',
       count(*) FILTER (WHERE segment NOT IN ('Enterprise', 'Mid-Market', 'Small Business', 'Startup')),
       string_agg(DISTINCT segment, ' | ') FILTER (WHERE segment NOT IN ('Enterprise', 'Mid-Market', 'Small Business', 'Startup'))
FROM c
UNION ALL
SELECT 'customers', 'Non-standard country label',
       count(*) FILTER (WHERE country NOT IN ('USA', 'UK', 'Canada', 'Germany', 'France', 'Australia', 'Other')),
       string_agg(DISTINCT country, ' | ') FILTER (WHERE country NOT IN ('USA', 'UK', 'Canada', 'Germany', 'France', 'Australia', 'Other'))
FROM c
UNION ALL
SELECT 'customers', 'Non-standard plan label',
       count(*) FILTER (WHERE plan NOT IN ('Basic', 'Professional', 'Business', 'Enterprise')),
       string_agg(DISTINCT plan, ' | ') FILTER (WHERE plan NOT IN ('Basic', 'Professional', 'Business', 'Enterprise'))
FROM c
UNION ALL
SELECT 'customers', 'MRR missing or stored with symbols',
       count(*) FILTER (WHERE mrr IS NULL OR mrr !~ '^\d+$'),
       min(mrr) FILTER (WHERE mrr LIKE '$%')
FROM c
UNION ALL
SELECT 'customers', 'Usage score missing', count(*) FILTER (WHERE usage_score IS NULL), NULL FROM c
UNION ALL
SELECT 'customers', 'NPS stored as text N/A', count(*) FILTER (WHERE nps_score = 'N/A'), NULL FROM c
UNION ALL
SELECT 'customers', 'Churn date placeholder (NULL / N/A text)',
       count(*) FILTER (WHERE churn_date IN ('NULL', 'N/A')), NULL FROM c
UNION ALL
SELECT 'transactions', 'Exact duplicate rows (batch loaded twice)',
       (SELECT count(*) - count(DISTINCT t::text) FROM t), NULL
UNION ALL
SELECT 'transactions', 'Failed payment attempts',
       count(*) FILTER (WHERE lower(trim(status)) = 'failed'), NULL FROM t
UNION ALL
SELECT 'transactions', 'Payments from an unknown customer',
       count(*) FILTER (WHERE upper(trim(customer_ref)) NOT IN (SELECT upper(trim(customer_id)) FROM raw.customers)),
       min(customer_ref) FILTER (WHERE upper(trim(customer_ref)) NOT IN (SELECT upper(trim(customer_id)) FROM raw.customers))
FROM t
UNION ALL
SELECT 'transactions', 'Amount stored with $ or thousands separator',
       count(*) FILTER (WHERE amount ~ '[$,]'), min(amount) FILTER (WHERE amount ~ ',') FROM t
UNION ALL
SELECT 'transactions', 'Date not in ISO format',
       count(*) FILTER (WHERE txn_date !~ '^\d{4}-\d{2}-\d{2}$'), min(txn_date) FILTER (WHERE txn_date ~ '/') FROM t
UNION ALL
SELECT 'transactions', 'Inconsistent status / currency casing',
       count(*) FILTER (WHERE status NOT IN ('Completed', 'Failed') OR currency <> 'USD'), NULL FROM t
UNION ALL
SELECT 'transactions', 'Non-standard payment method label',
       count(*) FILTER (WHERE payment_method NOT IN ('Credit Card', 'ACH', 'Wire Transfer', 'PayPal')),
       string_agg(DISTINCT payment_method, ' | ') FILTER (WHERE payment_method NOT IN ('Credit Card', 'ACH', 'Wire Transfer', 'PayPal'))
FROM t;

SELECT * FROM quality.raw_profile ORDER BY source, issue;
