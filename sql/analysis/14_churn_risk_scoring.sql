-- =============================================================================
-- 14_churn_risk_scoring.sql
-- Q: Who is likely to churn in the next six months?
-- A transparent scoring model built entirely in SQL:
--   1. Point-in-time snapshots every quarter (Jun 2020 to Dec 2023). Each holds only
--      customers active on that date and only what was known then; the label is
--      "churned within the next 6 months". No end-of-history fields are used.
--   2. Learn a churn-probability table by usage band x tenure band, smoothed toward
--      the overall rate so small cells do not produce extreme scores.
--   3. Test on a later, untouched snapshot (2024-06-30 -> H2 2024): AUC computed
--      with the Mann-Whitney rank formula, lift and calibration by decile.
--   4. Score every active customer for H1 2025.
-- =============================================================================

CREATE OR REPLACE FUNCTION analytics.snapshot(p_date date)
RETURNS TABLE (snapshot_date date, customer_id text, mrr numeric, usage_band text, tenure_band text,
               churned_next_6m boolean)
LANGUAGE sql STABLE AS $$
    SELECT p_date, c.customer_id, c.mrr,
           CASE WHEN c.usage_score IS NULL THEN 'Unknown'
                WHEN c.usage_score <= 40 THEN '0-40' WHEN c.usage_score <= 60 THEN '41-60'
                WHEN c.usage_score <= 80 THEN '61-80' ELSE '81-100' END,
           CASE WHEN p_date - c.signup_date < 183 THEN '0-5 mo'
                WHEN p_date - c.signup_date < 365 THEN '6-11 mo'
                WHEN p_date - c.signup_date < 548 THEN '12-17 mo'
                WHEN p_date - c.signup_date < 730 THEN '18-23 mo' ELSE '24+ mo' END,
           (c.churn_date IS NOT NULL AND c.churn_date <= p_date + interval '6 months')
    FROM core.dim_customer c
    WHERE c.signup_date <= p_date AND (c.churn_date IS NULL OR c.churn_date > p_date)
$$;

-- 1. Training snapshots
CREATE TABLE analytics.churn_train AS
SELECT s.*
FROM generate_series(date '2020-06-30', date '2023-12-31', interval '3 months') AS g(d)
CROSS JOIN LATERAL analytics.snapshot((date_trunc('month', g.d) + interval '1 month - 1 day')::date) s;

-- 2. Probability table with smoothing (k = 25 pseudo-observations at the overall rate)
CREATE TABLE analytics.churn_risk_table AS
WITH overall AS (SELECT avg(churned_next_6m::int)::numeric AS p0 FROM analytics.churn_train)
SELECT usage_band, tenure_band, count(*) AS observations,
       sum(churned_next_6m::int) AS churned,
       round((sum(churned_next_6m::int) + 25 * (SELECT p0 FROM overall)) / (count(*) + 25), 5) AS churn_prob_6m
FROM analytics.churn_train
GROUP BY usage_band, tenure_band;

-- 3. Out-of-time test
CREATE TABLE analytics.churn_test AS
SELECT s.*, coalesce(r.churn_prob_6m, (SELECT avg(churned_next_6m::int) FROM analytics.churn_train)) AS score
FROM analytics.snapshot(date '2024-06-30') s
LEFT JOIN analytics.churn_risk_table r USING (usage_band, tenure_band);

CREATE TABLE analytics.churn_model_evaluation AS
WITH ranked AS (
    SELECT churned_next_6m AS y, score,
           -- average rank for ties
           rank() OVER (ORDER BY score) + (count(*) OVER (PARTITION BY score) - 1) / 2.0 AS r
    FROM analytics.churn_test
),
auc AS (
    SELECT (sum(r) FILTER (WHERE y) - count(*) FILTER (WHERE y) * (count(*) FILTER (WHERE y) + 1) / 2.0)
           / (count(*) FILTER (WHERE y) * count(*) FILTER (WHERE NOT y)) AS auc,
           count(*) AS customers, count(*) FILTER (WHERE y) AS churners
    FROM ranked
),
usage_only AS (   -- baseline: rank by usage band alone
    SELECT (sum(r) FILTER (WHERE y) - count(*) FILTER (WHERE y) * (count(*) FILTER (WHERE y) + 1) / 2.0)
           / (count(*) FILTER (WHERE y) * count(*) FILTER (WHERE NOT y)) AS auc
    FROM (SELECT churned_next_6m AS y,
                 rank() OVER (ORDER BY ub) + (count(*) OVER (PARTITION BY ub) - 1) / 2.0 AS r
          FROM (SELECT churned_next_6m, CASE usage_band WHEN '0-40' THEN 4 WHEN '41-60' THEN 3
                                                        WHEN '61-80' THEN 2 WHEN '81-100' THEN 1 ELSE 2.5 END AS ub
                FROM analytics.churn_test) z) x
),
deciles AS (
    SELECT churned_next_6m AS y, score, ntile(10) OVER (ORDER BY score DESC, customer_id) AS decile
    FROM analytics.churn_test
)
SELECT 'ROC AUC (scoring table)' AS metric, round(auc, 4) AS value FROM auc
UNION ALL SELECT 'ROC AUC (usage band only, baseline)', round(auc, 4) FROM usage_only
UNION ALL SELECT 'Test customers (active 2024-06-30)', customers FROM auc
UNION ALL SELECT 'Churned in H2 2024', churners FROM auc
UNION ALL SELECT 'Base churn rate', round(churners::numeric / customers, 4) FROM auc
UNION ALL SELECT 'Lift in top decile',
                 round(avg(y::int) FILTER (WHERE decile = 1) / avg(y::int), 2) FROM deciles
UNION ALL SELECT 'Share of churners in top 20%',
                 round(sum(y::int) FILTER (WHERE decile <= 2)::numeric / sum(y::int), 4) FROM deciles
UNION ALL SELECT 'Predicted churners (sum of scores)', round(sum(score), 1) FROM analytics.churn_test;

CREATE VIEW analytics.v_churn_calibration AS
SELECT decile, count(*) AS customers, round(avg(score), 4) AS predicted_rate,
       round(avg(churned_next_6m::int), 4) AS actual_rate
FROM (SELECT *, ntile(10) OVER (ORDER BY score DESC, customer_id) AS decile FROM analytics.churn_test) t
GROUP BY decile ORDER BY decile;

-- 4. Score the current base for H1 2025
CREATE TABLE analytics.churn_risk_current AS
WITH s AS (
    SELECT s.customer_id, s.mrr, s.usage_band, s.tenure_band,
           coalesce(r.churn_prob_6m, (SELECT avg(churned_next_6m::int) FROM analytics.churn_train)) AS churn_prob_6m
    FROM analytics.snapshot(date '2024-12-31') s
    LEFT JOIN analytics.churn_risk_table r USING (usage_band, tenure_band)
)
SELECT s.*, c.segment, c.plan, c.seats,
       CASE WHEN percent_rank() OVER (ORDER BY churn_prob_6m) >= 0.90 THEN 'High'
            WHEN percent_rank() OVER (ORDER BY churn_prob_6m) >= 0.70 THEN 'Medium' ELSE 'Low' END AS risk_tier,
       round(churn_prob_6m * s.mrr, 2) AS expected_mrr_loss
FROM s JOIN core.dim_customer c USING (customer_id);

SELECT usage_band, tenure_band, observations, churned, churn_prob_6m
FROM analytics.churn_risk_table ORDER BY churn_prob_6m DESC LIMIT 10;
SELECT * FROM analytics.churn_model_evaluation;
SELECT * FROM analytics.v_churn_calibration;
SELECT risk_tier, count(*) AS customers, round(avg(churn_prob_6m), 4) AS avg_prob,
       sum(mrr) AS mrr, sum(expected_mrr_loss) AS expected_mrr_loss_h1_2025
FROM analytics.churn_risk_current GROUP BY risk_tier ORDER BY avg_prob DESC;
