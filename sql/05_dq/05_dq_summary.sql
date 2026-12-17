CREATE OR REPLACE VIEW dq.summary AS
SELECT * FROM dq.stg_checks
UNION ALL BY NAME
SELECT * FROM dq.dwh_checks
UNION ALL BY NAME
SELECT * FROM dq.mart_checks;