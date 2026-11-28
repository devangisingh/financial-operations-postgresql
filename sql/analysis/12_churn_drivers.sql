-- =============================================================================
-- 12_churn_drivers.sql
-- Q: Which customers leave? Churn within the first 24 months, by attribute.
-- Only customers who signed up before 2023-01-01 are used, so everyone has had a
-- full 24 months to churn (no censoring bias). 95% Wilson intervals show which
-- differences are real.
-- Techniques: LATERAL unpivot, Wilson score interval, statistical sanity.
-- =============================================================================

CREATE TABLE analytics.churn_by_attribute AS
WITH base AS (
    SELECT c.*,
           (c.is_churned AND c.churn_date < c.signup_date + interval '24 months') AS churned_24m,
           CASE WHEN usage_score IS NULL THEN 'Unknown'
                WHEN usage_score <= 40 THEN '0-40' WHEN usage_score <= 60 THEN '41-60'
                WHEN usage_score <= 80 THEN '61-80' ELSE '81-100' END              AS usage_band,
           CASE WHEN nps_score IS NULL THEN 'Unknown' WHEN nps_score < 0 THEN 'Detractor (<0)'
                WHEN nps_score < 50 THEN 'Neutral (0-49)' ELSE 'Promoter (50+)' END AS nps_band,
           CASE WHEN support_tickets_monthly = 0 THEN '0' WHEN support_tickets_monthly <= 2 THEN '1-2'
                WHEN support_tickets_monthly <= 4 THEN '3-4' ELSE '5+' END          AS ticket_band
    FROM core.dim_customer c
    WHERE signup_date < date '2023-01-01'
),
long AS (
    SELECT b.churned_24m, d.attribute, d.value
    FROM base b
    CROSS JOIN LATERAL (VALUES
        ('Usage score', b.usage_band), ('NPS', b.nps_band), ('Support tickets / month', b.ticket_band),
        ('Contract length', b.contract_length_months || ' months'), ('Plan', b.plan),
        ('Segment', b.segment), ('Country', b.country), ('Industry', b.industry)
    ) AS d(attribute, value)
),
agg AS (
    SELECT attribute, value, count(*) AS customers, count(*) FILTER (WHERE churned_24m) AS churned
    FROM long GROUP BY 1, 2
)
SELECT attribute, value, customers, churned,
       round(churned::numeric / customers, 4) AS churn_rate_24m,
       -- Wilson score interval, z = 1.96
       round(((churned::numeric / customers + 1.9208 / customers)
              - 1.96 * sqrt((churned::numeric / customers) * (1 - churned::numeric / customers) / customers
                            + 0.9604 / power(customers::numeric, 2))) / (1 + 3.8416 / customers), 4) AS ci95_low,
       round(((churned::numeric / customers + 1.9208 / customers)
              + 1.96 * sqrt((churned::numeric / customers) * (1 - churned::numeric / customers) / customers
                            + 0.9604 / power(customers::numeric, 2))) / (1 + 3.8416 / customers), 4) AS ci95_high
FROM agg;

-- How much does each attribute separate churners? Range of churn rates across its values.
CREATE VIEW analytics.v_churn_driver_strength AS
SELECT attribute,
       min(churn_rate_24m) AS lowest_rate, max(churn_rate_24m) AS highest_rate,
       round(max(churn_rate_24m) - min(churn_rate_24m), 4) AS spread,
       bool_or(ci95_low > (SELECT churned::numeric / customers FROM
                             (SELECT sum(churned) AS churned, sum(customers) AS customers
                              FROM analytics.churn_by_attribute WHERE attribute = 'Plan') t)) AS any_group_clearly_above_average
FROM analytics.churn_by_attribute
WHERE value <> 'Unknown'
GROUP BY attribute
ORDER BY spread DESC;

SELECT * FROM analytics.v_churn_driver_strength;
SELECT attribute, value, customers, churned, churn_rate_24m, ci95_low, ci95_high
FROM analytics.churn_by_attribute
WHERE attribute IN ('Usage score', 'Contract length', 'NPS', 'Plan')
ORDER BY attribute, value;
