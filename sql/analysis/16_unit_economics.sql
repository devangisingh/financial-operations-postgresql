-- =============================================================================
-- 16_unit_economics.sql
-- Q: Where do we actually make money once support and acquisition are counted?
-- Costs come from core.assumptions (the data has revenue only). The sensitivity
-- table re-runs the key result across other assumption values.
-- Forward CLV uses each active customer's churn probability from script 14:
--   monthly hazard h = 1 - (1 - p6)^(1/6), monthly discount d,
--   CLV(5y) = MRR * margin * sum_{t=1..60} ((1-h)/(1+d))^t  (closed-form geometric sum)
-- =============================================================================

CREATE OR REPLACE FUNCTION analytics.a(p_name text) RETURNS numeric
LANGUAGE sql STABLE AS $$ SELECT value FROM core.assumptions WHERE name = p_name $$;

CREATE OR REPLACE FUNCTION analytics.cac(p_segment text) RETURNS numeric
LANGUAGE sql STABLE AS $$
    SELECT analytics.a(CASE p_segment WHEN 'Enterprise' THEN 'cac_enterprise' WHEN 'Mid-Market' THEN 'cac_mid_market'
                                      WHEN 'Small Business' THEN 'cac_small_business' ELSE 'cac_startup' END)
$$;

CREATE TABLE analytics.customer_economics AS
WITH rev AS (SELECT customer_id, sum(amount) AS revenue FROM core.fact_payment GROUP BY 1)
SELECT c.customer_id, c.segment, c.plan, c.mrr, c.seats, c.is_churned,
       greatest((coalesce(c.churn_date, date '2024-12-31') - c.signup_date) / 30.44, 1)          AS months_active,
       r.revenue,
       r.revenue * analytics.a('gross_margin')
         - c.support_tickets_monthly * analytics.a('cost_per_ticket')
           * greatest((coalesce(c.churn_date, date '2024-12-31') - c.signup_date) / 30.44, 1)    AS gross_profit,
       analytics.cac(c.segment)                                                                  AS cac,
       c.mrr * analytics.a('gross_margin') - c.support_tickets_monthly * analytics.a('cost_per_ticket') AS monthly_margin
FROM core.dim_customer c JOIN rev r USING (customer_id);

ALTER TABLE analytics.customer_economics
    ADD COLUMN contribution numeric GENERATED ALWAYS AS (gross_profit - cac) STORED,
    ADD COLUMN payback_months numeric GENERATED ALWAYS AS
        (CASE WHEN monthly_margin > 0 THEN round(cac / monthly_margin, 1) END) STORED;

CREATE VIEW analytics.v_profitability_by_plan AS
SELECT plan, count(*) AS customers, round(sum(revenue)) AS revenue, round(sum(gross_profit)) AS gross_profit,
       round(sum(cac)) AS acquisition_cost, round(sum(contribution)) AS contribution,
       round(sum(contribution) / sum(revenue), 4) AS contribution_margin,
       round(avg((contribution < 0)::int), 4) AS share_unprofitable,
       percentile_cont(0.5) WITHIN GROUP (ORDER BY payback_months) AS median_payback_months
FROM analytics.customer_economics GROUP BY plan ORDER BY contribution DESC;

CREATE VIEW analytics.v_profitability_by_segment AS
SELECT segment, count(*) AS customers, round(sum(revenue)) AS revenue, round(sum(contribution)) AS contribution,
       round(sum(contribution) / sum(revenue), 4) AS contribution_margin,
       round(avg((contribution < 0)::int), 4) AS share_unprofitable
FROM analytics.customer_economics GROUP BY segment ORDER BY contribution DESC;

-- Forward-looking value of active customers
CREATE TABLE analytics.customer_clv AS
WITH p AS (
    SELECT r.customer_id, r.segment, r.plan, r.mrr, r.churn_prob_6m, c.support_tickets_monthly,
           1 - power(1 - r.churn_prob_6m, 1 / 6.0)                         AS h,
           power(1 + analytics.a('annual_discount_rate'), 1 / 12.0) - 1     AS d
    FROM analytics.churn_risk_current r JOIN core.dim_customer c USING (customer_id)
),
q AS (SELECT p.*, (1 - h) / (1 + d) AS a FROM p)
SELECT customer_id, segment, plan, mrr, churn_prob_6m,
       round((mrr * analytics.a('gross_margin') - support_tickets_monthly * analytics.a('cost_per_ticket'))
             * a * (1 - power(a, 60)) / (1 - a), 2)                          AS clv_5y_net_of_support,
       analytics.cac(segment)                                                AS cac
FROM q;

CREATE VIEW analytics.v_ltv_to_cac AS
SELECT plan,
       round(avg(clv_5y_net_of_support / cac) FILTER (WHERE segment = 'Startup'), 2)        AS startup,
       round(avg(clv_5y_net_of_support / cac) FILTER (WHERE segment = 'Small Business'), 2) AS small_business,
       round(avg(clv_5y_net_of_support / cac) FILTER (WHERE segment = 'Mid-Market'), 2)     AS mid_market,
       round(avg(clv_5y_net_of_support / cac) FILTER (WHERE segment = 'Enterprise'), 2)     AS enterprise
FROM analytics.customer_clv c JOIN core.dim_plan USING (plan)
GROUP BY plan, tier ORDER BY tier;

-- Sensitivity: is the Basic-plan conclusion robust to the cost assumptions?
CREATE TABLE analytics.profitability_sensitivity AS
SELECT gm.v AS gross_margin, tc.v AS cost_per_ticket,
       round(sum(e.revenue * gm.v - c.support_tickets_monthly * tc.v * e.months_active - e.cac)) AS total_contribution,
       round(sum(e.revenue * gm.v - c.support_tickets_monthly * tc.v * e.months_active - e.cac)
             FILTER (WHERE e.plan = 'Basic')) AS basic_plan_contribution,
       round(avg((e.revenue * gm.v - c.support_tickets_monthly * tc.v * e.months_active - e.cac < 0)::int), 4)
           AS share_unprofitable
FROM (VALUES (0.70), (0.80), (0.85)) gm(v)
CROSS JOIN (VALUES (10), (15), (25)) tc(v)
CROSS JOIN analytics.customer_economics e
JOIN core.dim_customer c USING (customer_id)
GROUP BY gm.v, tc.v ORDER BY 1, 2;

SELECT * FROM analytics.v_profitability_by_plan;
SELECT * FROM analytics.v_profitability_by_segment;
SELECT * FROM analytics.v_ltv_to_cac;
SELECT * FROM analytics.profitability_sensitivity;
