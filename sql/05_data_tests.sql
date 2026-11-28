-- =============================================================================
-- 05_data_tests.sql
-- Automated checks. Each test is recorded in quality.test_results; the script
-- stops with an error if any test fails, so bad data never reaches analysis.
-- =============================================================================

CREATE TABLE quality.test_results (
    test_name text PRIMARY KEY,
    expected  text,
    actual    text,
    passed    boolean
);

WITH ctl AS (SELECT metric, value::numeric AS v FROM raw.control_totals)
INSERT INTO quality.test_results
SELECT 'Customer count matches finance control total',
       (SELECT v FROM ctl WHERE metric = 'customers')::text, count(*)::text,
       count(*) = (SELECT v FROM ctl WHERE metric = 'customers')
FROM core.dim_customer
UNION ALL
SELECT 'Churned customers match control total',
       (SELECT v FROM ctl WHERE metric = 'churned_customers')::text, count(*) FILTER (WHERE is_churned)::text,
       count(*) FILTER (WHERE is_churned) = (SELECT v FROM ctl WHERE metric = 'churned_customers')
FROM core.dim_customer
UNION ALL
SELECT 'Completed payment count matches control total',
       (SELECT v FROM ctl WHERE metric = 'completed_transactions')::text, count(*)::text,
       count(*) = (SELECT v FROM ctl WHERE metric = 'completed_transactions')
FROM core.fact_payment
UNION ALL
SELECT 'Revenue matches ledger to the cent',
       (SELECT v FROM ctl WHERE metric = 'completed_revenue')::text, sum(amount)::text,
       sum(amount) = (SELECT v FROM ctl WHERE metric = 'completed_revenue')
FROM core.fact_payment
UNION ALL
SELECT '2024 revenue matches ledger',
       (SELECT v FROM ctl WHERE metric = 'revenue_2024')::text, sum(amount)::text,
       sum(amount) = (SELECT v FROM ctl WHERE metric = 'revenue_2024')
FROM core.fact_payment WHERE payment_date BETWEEN '2024-01-01' AND '2024-12-31'
UNION ALL
SELECT 'Every raw transaction is either loaded or rejected with a reason',
       (SELECT count(*) FROM raw.transactions)::text,
       ((SELECT count(*) FROM core.fact_payment) + (SELECT count(*) FROM quality.rejected_transactions))::text,
       (SELECT count(*) FROM raw.transactions) =
       (SELECT count(*) FROM core.fact_payment) + (SELECT count(*) FROM quality.rejected_transactions)
UNION ALL
SELECT 'Every raw customer row is either loaded or rejected with a reason',
       (SELECT count(*) FROM raw.customers)::text,
       ((SELECT count(*) FROM core.dim_customer) + (SELECT count(*) FROM quality.rejected_customers))::text,
       (SELECT count(*) FROM raw.customers) =
       (SELECT count(*) FROM core.dim_customer) + (SELECT count(*) FROM quality.rejected_customers)
UNION ALL
SELECT 'No payment before signup', '0',
       count(*)::text, count(*) = 0
FROM core.fact_payment p JOIN core.dim_customer c USING (customer_id) WHERE p.payment_date < c.signup_date
UNION ALL
SELECT 'No payment after churn date', '0',
       count(*)::text, count(*) = 0
FROM core.fact_payment p JOIN core.dim_customer c USING (customer_id) WHERE p.payment_date > c.churn_date
UNION ALL
SELECT 'First payment falls on signup date for every customer', '5000',
       count(*)::text, count(*) = 5000
FROM (SELECT customer_id, min(payment_date) AS first_pay FROM core.fact_payment GROUP BY 1) f
JOIN core.dim_customer c USING (customer_id) WHERE f.first_pay = c.signup_date
UNION ALL
SELECT 'At most one payment per customer per month', '0',
       count(*)::text, count(*) = 0
FROM (SELECT customer_id, payment_month FROM core.fact_payment GROUP BY 1, 2 HAVING count(*) > 1) x
UNION ALL
SELECT 'Imputed MRR equals plan list price', '0',
       count(*)::text, count(*) = 0
FROM core.dim_customer c JOIN core.dim_plan p USING (plan) WHERE c.mrr_imputed AND c.mrr <> p.list_price;

SELECT * FROM quality.test_results ORDER BY passed, test_name;

DO $$
DECLARE n_failed int;
BEGIN
    SELECT count(*) INTO n_failed FROM quality.test_results WHERE NOT passed;
    IF n_failed > 0 THEN
        RAISE EXCEPTION '% data test(s) failed. See quality.test_results.', n_failed;
    END IF;
    RAISE NOTICE 'All % data tests passed.', (SELECT count(*) FROM quality.test_results);
END $$;
