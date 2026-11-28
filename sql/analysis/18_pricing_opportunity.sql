-- =============================================================================
-- 18_pricing_opportunity.sql
-- Q: Are we charging large customers enough?
-- Price is set by plan only. If plan choice tracked company size, large teams would
-- sit on the higher plans. This checks that and sizes the gap.
-- Techniques: CORR, conditional crosstab, scenario sizing.
-- =============================================================================

CREATE VIEW analytics.v_segment_plan_mix AS
SELECT segment,
       count(*) FILTER (WHERE plan = 'Basic')        AS basic,
       count(*) FILTER (WHERE plan = 'Professional') AS professional,
       count(*) FILTER (WHERE plan = 'Business')     AS business,
       count(*) FILTER (WHERE plan = 'Enterprise')   AS enterprise,
       round(avg(seats), 1)                          AS avg_seats,
       round(avg(mrr), 2)                            AS avg_mrr
FROM core.dim_customer WHERE NOT is_churned
GROUP BY segment ORDER BY avg_seats DESC;

CREATE TABLE analytics.underpriced_accounts AS
SELECT c.customer_id, c.segment, c.plan, c.seats, c.mrr, r.churn_prob_6m, r.risk_tier,
       399 - c.mrr AS mrr_uplift_if_moved_to_business
FROM core.dim_customer c
JOIN analytics.churn_risk_current r USING (customer_id)
WHERE NOT c.is_churned AND c.seats >= 50 AND c.plan IN ('Basic', 'Professional')
ORDER BY c.seats DESC;

CREATE VIEW analytics.v_pricing_summary AS
SELECT round(corr(seats, mrr)::numeric, 4)                                                AS corr_seats_vs_mrr,
       (SELECT count(*) FROM analytics.underpriced_accounts)                              AS large_teams_on_low_plans,
       (SELECT sum(mrr) FROM analytics.underpriced_accounts)                              AS their_current_mrr,
       (SELECT sum(mrr_uplift_if_moved_to_business) FROM analytics.underpriced_accounts)  AS mrr_uplift_full,
       (SELECT round(0.30 * sum(mrr_uplift_if_moved_to_business) * 12)
        FROM analytics.underpriced_accounts WHERE risk_tier <> 'High')                    AS arr_uplift_at_30pct_adoption_low_risk_only,
       count(*) FILTER (WHERE segment = 'Enterprise' AND plan = 'Basic')                  AS enterprise_customers_on_basic
FROM core.dim_customer WHERE NOT is_churned;

SELECT * FROM analytics.v_segment_plan_mix;
SELECT * FROM analytics.v_pricing_summary;
