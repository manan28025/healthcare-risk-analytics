-- 04_features.sql
-- One row per patient. Time split to avoid leakage:
--   lookback window : 2018-01-01 to 2019-12-31  -> features
--   index date      : 2020-01-01
--   outcome window  : 2020-01-01 to 2020-12-31  -> label
-- Label: high_utilizer = 1 if the patient is in the top 20% of total claim cost in the outcome year.

DROP TABLE IF EXISTS hc.patient_features;

CREATE TABLE hc.patient_features AS
WITH params AS (
    SELECT DATE '2018-01-01' AS lb_start,
           DATE '2020-01-01' AS index_date,
           DATE '2021-01-01' AS out_end
),

-- Cohort: alive at index date and seen at least once in the lookback window
cohort AS (
    SELECT p.patient_id, p.gender, p.race,
           DATE_PART('year', AGE((SELECT index_date FROM params), p.birth_date))::INT AS age_at_index
    FROM hc.patients p
    WHERE (p.death_date IS NULL OR p.death_date >= (SELECT index_date FROM params))
      AND p.birth_date < (SELECT index_date FROM params)
      AND EXISTS (
          SELECT 1 FROM hc.encounters e
          WHERE e.patient_id = p.patient_id
            AND e.start_ts >= (SELECT lb_start FROM params)
            AND e.start_ts <  (SELECT index_date FROM params))
),

-- Utilization in the lookback window
lb_enc AS (
    SELECT e.patient_id,
           COUNT(*)                                                    AS enc_total,
           COUNT(*) FILTER (WHERE encounter_class = 'wellness')        AS enc_wellness,
           COUNT(*) FILTER (WHERE encounter_class = 'ambulatory')      AS enc_ambulatory,
           COUNT(*) FILTER (WHERE encounter_class = 'outpatient')      AS enc_outpatient,
           COUNT(*) FILTER (WHERE encounter_class = 'urgentcare')      AS enc_urgentcare,
           COUNT(*) FILTER (WHERE encounter_class = 'emergency')       AS enc_emergency,
           COUNT(*) FILTER (WHERE encounter_class = 'inpatient')       AS enc_inpatient,
           COALESCE(SUM(total_claim_cost), 0)                          AS cost_total,
           COALESCE(SUM(total_claim_cost - payer_coverage), 0)         AS cost_out_of_pocket,
           COUNT(*) FILTER (WHERE start_ts >= DATE '2019-01-01')       AS enc_last_12m,
           (SELECT index_date FROM params) - MAX(start_ts)::date       AS days_since_last_visit
    FROM hc.encounters e, params
    WHERE e.start_ts >= params.lb_start AND e.start_ts < params.index_date
    GROUP BY e.patient_id
),

-- Claims in the lookback window
lb_claims AS (
    SELECT c.patient_id,
           COUNT(*)                                                     AS claims_count,
           COUNT(*) FILTER (WHERE claim_type = '2')                     AS claims_institutional
    FROM hc.claims c, params
    WHERE c.service_date >= params.lb_start AND c.service_date < params.index_date
    GROUP BY c.patient_id
),

-- Chronic conditions active on the index date
active_cond AS (
    SELECT c.patient_id, LOWER(c.description) AS d
    FROM hc.conditions c, params
    WHERE c.start_date < params.index_date
      AND (c.stop_date IS NULL OR c.stop_date >= params.index_date)
),
cond_flags AS (
    SELECT patient_id,
           COUNT(DISTINCT d) FILTER (WHERE d LIKE '%(disorder)%' OR d IN ('diabetes','hypertension','prediabetes','asthma','stroke','coronary heart disease'))
                                                                      AS n_active_disorders,
           MAX(CASE WHEN d LIKE '%diabet%' AND d <> 'prediabetes' THEN 1 ELSE 0 END) AS has_diabetes,
           MAX(CASE WHEN d = 'hypertension'                    THEN 1 ELSE 0 END) AS has_hypertension,
           MAX(CASE WHEN d LIKE '%kidney disease%'             THEN 1 ELSE 0 END) AS has_ckd,
           MAX(CASE WHEN d LIKE '%heart%'                      THEN 1 ELSE 0 END) AS has_heart_disease,
           MAX(CASE WHEN d LIKE '%emphysema%' OR d LIKE '%chronic obstructive%' THEN 1 ELSE 0 END) AS has_copd,
           MAX(CASE WHEN d LIKE '%asthma%'                     THEN 1 ELSE 0 END) AS has_asthma,
           MAX(CASE WHEN d LIKE '%neoplasm%' OR d LIKE '%cancer%' THEN 1 ELSE 0 END) AS has_cancer,
           MAX(CASE WHEN d LIKE '%obes%'                       THEN 1 ELSE 0 END) AS has_obesity
    FROM active_cond
    GROUP BY patient_id
),

-- Outcome: cost in the outcome year
outcome AS (
    SELECT e.patient_id,
           COALESCE(SUM(total_claim_cost), 0) AS outcome_cost,
           COUNT(*)                           AS outcome_encounters
    FROM hc.encounters e, params
    WHERE e.start_ts >= params.index_date AND e.start_ts < params.out_end
    GROUP BY e.patient_id
)

SELECT co.patient_id,
       co.age_at_index,
       CASE WHEN co.gender = 'F' THEN 1 ELSE 0 END             AS is_female,
       co.race,
       CASE WHEN co.age_at_index < 18 THEN '0-17'
            WHEN co.age_at_index < 40 THEN '18-39'
            WHEN co.age_at_index < 65 THEN '40-64'
            ELSE '65+' END                                       AS age_band,
       le.enc_total, le.enc_wellness, le.enc_ambulatory, le.enc_outpatient,
       le.enc_urgentcare, le.enc_emergency, le.enc_inpatient, le.enc_last_12m,
       le.days_since_last_visit,
       ROUND(le.cost_total, 2)                                   AS cost_total,
       ROUND(le.cost_out_of_pocket, 2)                           AS cost_out_of_pocket,
       COALESCE(lc.claims_count, 0)                              AS claims_count,
       COALESCE(lc.claims_institutional, 0)                      AS claims_institutional,
       COALESCE(cf.n_active_disorders, 0)                        AS n_active_disorders,
       COALESCE(cf.has_diabetes, 0)      AS has_diabetes,
       COALESCE(cf.has_hypertension, 0)  AS has_hypertension,
       COALESCE(cf.has_ckd, 0)           AS has_ckd,
       COALESCE(cf.has_heart_disease, 0) AS has_heart_disease,
       COALESCE(cf.has_copd, 0)          AS has_copd,
       COALESCE(cf.has_asthma, 0)        AS has_asthma,
       COALESCE(cf.has_cancer, 0)        AS has_cancer,
       COALESCE(cf.has_obesity, 0)       AS has_obesity,
       ROUND(COALESCE(o.outcome_cost, 0), 2)                     AS outcome_cost,
       COALESCE(o.outcome_encounters, 0)                         AS outcome_encounters
FROM cohort co
JOIN lb_enc le          ON le.patient_id = co.patient_id
LEFT JOIN lb_claims lc  ON lc.patient_id = co.patient_id
LEFT JOIN cond_flags cf ON cf.patient_id = co.patient_id
LEFT JOIN outcome o     ON o.patient_id  = co.patient_id;

-- Label: top 20% of outcome-year cost
ALTER TABLE hc.patient_features ADD COLUMN high_utilizer INT;
UPDATE hc.patient_features pf
SET high_utilizer = CASE WHEN r.pr >= 0.80 THEN 1 ELSE 0 END
FROM (SELECT patient_id, PERCENT_RANK() OVER (ORDER BY outcome_cost) AS pr
      FROM hc.patient_features) r
WHERE r.patient_id = pf.patient_id;

ALTER TABLE hc.patient_features ADD PRIMARY KEY (patient_id);
