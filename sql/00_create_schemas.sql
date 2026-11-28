-- =============================================================================
-- 00_create_schemas.sql
-- Layers: raw (as delivered) -> staging (typed, cleaned) -> core (star schema)
--         -> analytics (answers). quality holds profiling results and rejects.
-- Re-runnable: drops and rebuilds everything.
-- =============================================================================

DROP SCHEMA IF EXISTS analytics CASCADE;
DROP SCHEMA IF EXISTS core      CASCADE;
DROP SCHEMA IF EXISTS staging   CASCADE;
DROP SCHEMA IF EXISTS quality   CASCADE;
DROP SCHEMA IF EXISTS raw       CASCADE;

CREATE SCHEMA raw;
CREATE SCHEMA staging;
CREATE SCHEMA core;
CREATE SCHEMA analytics;
CREATE SCHEMA quality;

COMMENT ON SCHEMA raw       IS 'Source files loaded as text, untouched';
COMMENT ON SCHEMA staging   IS 'Typed, standardised and de-duplicated records';
COMMENT ON SCHEMA core      IS 'Star schema used by every analysis';
COMMENT ON SCHEMA analytics IS 'Analysis tables and BI-ready views';
COMMENT ON SCHEMA quality   IS 'Data profiling results, rejected rows and test outcomes';

-- Business assumptions live in one table so every query uses the same numbers.
CREATE TABLE core.assumptions (
    name        text PRIMARY KEY,
    value       numeric NOT NULL,
    description text    NOT NULL
);

INSERT INTO core.assumptions VALUES
    ('gross_margin',            0.80, 'Typical SaaS gross margin'),
    ('cost_per_ticket',         15,   'Support cost per ticket (tickets are a monthly average)'),
    ('cac_enterprise',          6000, 'Acquisition cost, Enterprise segment'),
    ('cac_mid_market',          2000, 'Acquisition cost, Mid-Market segment'),
    ('cac_small_business',      600,  'Acquisition cost, Small Business segment'),
    ('cac_startup',             300,  'Acquisition cost, Startup segment'),
    ('annual_discount_rate',    0.10, 'Discount rate for lifetime value'),
    ('analysis_date_yyyymmdd',  20241231, 'Snapshot date for the analysis');
