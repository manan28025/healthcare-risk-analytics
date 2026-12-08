-- 02_quality_checks.sql
-- Each query returns: check_name, check_type, failed_rows, total_rows.
-- failed_rows = 0 means the check passed. Python runs this and writes outputs/quality_report.csv.

-- ---------- Completeness ----------
SELECT 'patients.birth_date is null' AS check_name, 'completeness' AS check_type,
       COUNT(*) FILTER (WHERE birth_date IS NULL) AS failed_rows, COUNT(*) AS total_rows
FROM hc.patients
UNION ALL
SELECT 'patients.gender is null', 'completeness',
       COUNT(*) FILTER (WHERE gender IS NULL), COUNT(*) FROM hc.patients
UNION ALL
SELECT 'encounters.stop_ts is null', 'completeness',
       COUNT(*) FILTER (WHERE stop_ts IS NULL), COUNT(*) FROM hc.encounters
UNION ALL
SELECT 'encounters.total_claim_cost is null', 'completeness',
       COUNT(*) FILTER (WHERE total_claim_cost IS NULL), COUNT(*) FROM hc.encounters
UNION ALL
SELECT 'claims.encounter_id is null', 'completeness',
       COUNT(*) FILTER (WHERE encounter_id IS NULL), COUNT(*) FROM hc.claims

-- ---------- Relational consistency (orphans) ----------
UNION ALL
SELECT 'encounters -> patients (orphan patient_id)', 'relational',
       COUNT(*) FILTER (WHERE p.patient_id IS NULL), COUNT(*)
FROM hc.encounters e LEFT JOIN hc.patients p USING (patient_id)
UNION ALL
SELECT 'conditions -> encounters (orphan encounter_id)', 'relational',
       COUNT(*) FILTER (WHERE e.encounter_id IS NULL), COUNT(*)
FROM hc.conditions c LEFT JOIN hc.encounters e USING (encounter_id)
UNION ALL
SELECT 'conditions patient matches its encounter patient', 'relational',
       COUNT(*) FILTER (WHERE c.patient_id <> e.patient_id), COUNT(*)
FROM hc.conditions c JOIN hc.encounters e USING (encounter_id)
UNION ALL
SELECT 'claims -> patients (orphan patient_id)', 'relational',
       COUNT(*) FILTER (WHERE p.patient_id IS NULL), COUNT(*)
FROM hc.claims cl LEFT JOIN hc.patients p USING (patient_id)
UNION ALL
SELECT 'claims -> encounters (orphan encounter_id)', 'relational',
       COUNT(*) FILTER (WHERE e.encounter_id IS NULL), COUNT(*)
FROM hc.claims cl LEFT JOIN hc.encounters e USING (encounter_id)

-- ---------- Validity / logic ----------
UNION ALL
SELECT 'encounters stop before start', 'validity',
       COUNT(*) FILTER (WHERE stop_ts < start_ts), COUNT(*) FROM hc.encounters
UNION ALL
SELECT 'encounters negative cost', 'validity',
       COUNT(*) FILTER (WHERE total_claim_cost < 0 OR payer_coverage < 0), COUNT(*) FROM hc.encounters
UNION ALL
SELECT 'encounters payer_coverage > total_claim_cost', 'validity',
       COUNT(*) FILTER (WHERE payer_coverage > total_claim_cost), COUNT(*) FROM hc.encounters
UNION ALL
SELECT 'encounters before patient birth', 'validity',
       COUNT(*) FILTER (WHERE e.start_ts::date < p.birth_date), COUNT(*)
FROM hc.encounters e JOIN hc.patients p USING (patient_id)
UNION ALL
SELECT 'conditions stop before start', 'validity',
       COUNT(*) FILTER (WHERE stop_date < start_date), COUNT(*) FROM hc.conditions;
