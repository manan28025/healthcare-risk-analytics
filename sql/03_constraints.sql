-- 03_constraints.sql
-- Added only after 02_quality_checks.sql passes, so the database itself
-- guards relational consistency from here on.

ALTER TABLE hc.encounters ADD CONSTRAINT fk_enc_patient  FOREIGN KEY (patient_id)   REFERENCES hc.patients (patient_id);
ALTER TABLE hc.conditions ADD CONSTRAINT fk_cond_patient FOREIGN KEY (patient_id)   REFERENCES hc.patients (patient_id);
ALTER TABLE hc.conditions ADD CONSTRAINT fk_cond_enc     FOREIGN KEY (encounter_id) REFERENCES hc.encounters (encounter_id);
ALTER TABLE hc.claims     ADD CONSTRAINT fk_claim_patient FOREIGN KEY (patient_id)  REFERENCES hc.patients (patient_id);
ALTER TABLE hc.claims     ADD CONSTRAINT fk_claim_enc     FOREIGN KEY (encounter_id) REFERENCES hc.encounters (encounter_id);

CREATE INDEX ix_enc_patient_start ON hc.encounters (patient_id, start_ts);
CREATE INDEX ix_cond_patient      ON hc.conditions (patient_id);
CREATE INDEX ix_claim_patient     ON hc.claims (patient_id, service_date);
