-- 05_powerbi_views.sql
-- Clean views for Power BI. Connect Power BI to PostgreSQL directly, or use the CSV copies in powerbi/data/.

-- Dimension: one row per patient
CREATE OR REPLACE VIEW hc.v_dim_patient AS
SELECT p.patient_id,
       p.gender,
       p.race,
       p.county,
       DATE_PART('year', AGE(DATE '2020-01-01', p.birth_date))::INT AS age_2020,
       CASE WHEN AGE(DATE '2020-01-01', p.birth_date) < INTERVAL '18 years' THEN '0-17'
            WHEN AGE(DATE '2020-01-01', p.birth_date) < INTERVAL '40 years' THEN '18-39'
            WHEN AGE(DATE '2020-01-01', p.birth_date) < INTERVAL '65 years' THEN '40-64'
            ELSE '65+' END                                             AS age_band
FROM hc.patients p;

-- Fact: one row per encounter (2015 onwards)
CREATE OR REPLACE VIEW hc.v_fact_encounters AS
SELECT e.encounter_id,
       e.patient_id,
       e.start_ts::date                              AS encounter_date,
       DATE_PART('year', e.start_ts)::INT            AS encounter_year,
       e.encounter_class,
       e.description,
       e.total_claim_cost,
       e.payer_coverage,
       e.total_claim_cost - e.payer_coverage         AS out_of_pocket,
       CASE WHEN e.encounter_class = 'inpatient'
            THEN EXTRACT(EPOCH FROM (e.stop_ts - e.start_ts)) / 86400.0 END AS inpatient_days
FROM hc.encounters e
WHERE e.start_ts >= DATE '2015-01-01';

-- Patient risk: model features + score, for the risk page
CREATE OR REPLACE VIEW hc.v_patient_risk AS
SELECT f.patient_id, f.age_band, f.is_female, f.enc_total, f.enc_emergency, f.enc_inpatient,
       f.cost_total AS prior_2yr_cost, f.n_active_disorders,
       f.has_diabetes, f.has_hypertension, f.has_ckd, f.has_heart_disease, f.has_copd, f.has_cancer,
       f.outcome_cost AS cost_2020, f.high_utilizer,
       r.risk_score, r.risk_tier
FROM hc.patient_features f
JOIN hc.patient_risk_scores r USING (patient_id);

-- KPI summary by year (handy as a quick check of the DAX measures)
CREATE OR REPLACE VIEW hc.v_kpi_yearly AS
SELECT encounter_year,
       COUNT(DISTINCT patient_id)                                                  AS active_patients,
       COUNT(*)                                                                    AS encounters,
       ROUND(1000.0 * COUNT(*) FILTER (WHERE encounter_class = 'emergency')
             / COUNT(DISTINCT patient_id), 1)                                      AS ed_visits_per_1000,
       ROUND(1000.0 * COUNT(*) FILTER (WHERE encounter_class = 'inpatient')
             / COUNT(DISTINCT patient_id), 1)                                      AS admissions_per_1000,
       ROUND(SUM(total_claim_cost) / COUNT(DISTINCT patient_id), 0)                AS cost_per_patient,
       ROUND(100.0 * SUM(payer_coverage) / NULLIF(SUM(total_claim_cost), 0), 1)   AS payer_coverage_pct
FROM hc.v_fact_encounters
GROUP BY encounter_year
ORDER BY encounter_year;
