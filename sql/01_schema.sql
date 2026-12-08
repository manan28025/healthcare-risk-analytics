-- 01_schema.sql
-- Four core tables from Synthea. Direct identifiers (SSN, names, address,
-- passport, licence) are dropped at load time even though the data is synthetic.

DROP SCHEMA IF EXISTS hc CASCADE;
CREATE SCHEMA hc;

CREATE TABLE hc.patients (
    patient_id          TEXT PRIMARY KEY,
    birth_date          DATE NOT NULL,
    death_date          DATE,
    marital             TEXT,
    race                TEXT,
    ethnicity           TEXT,
    gender              TEXT,
    county              TEXT,
    healthcare_expenses NUMERIC(14,2),
    healthcare_coverage NUMERIC(14,2)
);

CREATE TABLE hc.encounters (
    encounter_id     TEXT PRIMARY KEY,
    patient_id       TEXT NOT NULL,
    start_ts         TIMESTAMP NOT NULL,
    stop_ts          TIMESTAMP,
    encounter_class  TEXT NOT NULL,   -- wellness, ambulatory, outpatient, urgentcare, emergency, inpatient
    code             TEXT,
    description      TEXT,
    base_cost        NUMERIC(12,2),
    total_claim_cost NUMERIC(12,2),
    payer_coverage   NUMERIC(12,2),
    reason_code      TEXT,
    reason_desc      TEXT
);

CREATE TABLE hc.conditions (
    condition_row_id SERIAL PRIMARY KEY,
    patient_id       TEXT NOT NULL,
    encounter_id     TEXT NOT NULL,
    start_date       DATE NOT NULL,
    stop_date        DATE,
    code             TEXT NOT NULL,
    description      TEXT
);

CREATE TABLE hc.claims (
    claim_id       TEXT PRIMARY KEY,
    patient_id     TEXT NOT NULL,
    encounter_id   TEXT,              -- Synthea APPOINTMENTID
    service_date   TIMESTAMP NOT NULL,
    diagnosis1     TEXT,
    status_primary TEXT,              -- BILLED / CLOSED
    status_patient TEXT,
    outstanding_primary NUMERIC(12,2),
    outstanding_patient NUMERIC(12,2),
    claim_type     TEXT               -- 1 = professional, 2 = institutional
);
