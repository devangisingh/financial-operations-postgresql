-- =============================================================================
-- 15_rfm_segmentation.sql
-- Q: How should we group customers for retention and expansion work?
-- RFM adapted to subscriptions: classic recency quintiles break here because every
-- active customer was billed in the last ~31 days, so R encodes status instead.
--   R: 5 = active, 3 = churned within 90 days, 2 = within a year, 1 = longer ago
--   F: months billed (quintile)   M: lifetime revenue (quintile)
-- Techniques: NTILE, CASE-based segment rules, segment-level economics.
-- =============================================================================

CREATE TABLE analytics.rfm AS
WITH base AS (
    SELECT c.customer_id, c.is_churned, c.churn_date, c.plan, c.segment,
           count(p.*)                                AS months_billed,
           sum(p.amount)                             AS lifetime_revenue,
           max(p.payment_date)                       AS last_payment
    FROM core.dim_customer c JOIN core.fact_payment p USING (customer_id)
    GROUP BY c.customer_id, c.is_churned, c.churn_date, c.plan, c.segment
),
scored AS (
    SELECT b.*,
           CASE WHEN NOT is_churned THEN 5
                WHEN date '2024-12-31' - churn_date <= 90  THEN 3
                WHEN date '2024-12-31' - churn_date <= 365 THEN 2 ELSE 1 END AS r,
           ntile(5) OVER (ORDER BY months_billed, customer_id)               AS f,
           ntile(5) OVER (ORDER BY lifetime_revenue, customer_id)            AS m
    FROM base b
)
SELECT *, r::text || f::text || m::text AS rfm_code,
       CASE WHEN r = 5 AND (f + m) / 2.0 >= 4.5 THEN 'Champions'
            WHEN r = 5 AND (f + m) / 2.0 >= 3.5 THEN 'Loyal'
            WHEN r = 5 AND (f + m) / 2.0 >= 2   THEN 'Growing'
            WHEN r = 5                          THEN 'New / low spend'
            WHEN r >= 3 AND (f + m) / 2.0 >= 3  THEN 'Recently lost, high value'
            WHEN r >= 2                         THEN 'Recently lost'
            ELSE 'Lost' END AS rfm_segment
FROM scored;

CREATE VIEW analytics.v_rfm_segments AS
SELECT rfm_segment, count(*) AS customers,
       round(count(*)::numeric / sum(count(*)) OVER (), 4)                 AS share_customers,
       sum(lifetime_revenue)                                               AS lifetime_revenue,
       round(sum(lifetime_revenue) / sum(sum(lifetime_revenue)) OVER (), 4) AS share_revenue,
       round(avg(months_billed), 1)                                        AS avg_months_billed,
       CASE rfm_segment
           WHEN 'Champions'                 THEN 'Protect: executive sponsor, early access, renewal planning'
           WHEN 'Loyal'                     THEN 'Expand: seat or plan upgrades, annual prepay offers'
           WHEN 'Growing'                   THEN 'Deepen usage: onboarding of extra teams and features'
           WHEN 'New / low spend'           THEN 'Onboard: usage milestones in the first 90 days'
           WHEN 'Recently lost, high value' THEN 'Win back: personal outreach within 90 days'
           WHEN 'Recently lost'             THEN 'Exit survey, low-cost win-back email'
           ELSE 'Suppress from paid campaigns' END                         AS recommended_action
FROM analytics.rfm
GROUP BY rfm_segment
ORDER BY sum(lifetime_revenue) DESC;

SELECT * FROM analytics.v_rfm_segments;
