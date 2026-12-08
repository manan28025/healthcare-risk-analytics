"""Step 1: create schema, load Synthea CSVs into PostgreSQL, run data-quality checks,
then add foreign keys once the checks pass."""
import io
import sys

import pandas as pd

from db import OUT, RAW, SQL, connect, query_df, run_sql_file

# Synthea column -> our column. Anything not listed (SSN, names, address, ...) is dropped.
TABLES = {
    "patients": {
        "file": "patients.csv",
        "cols": {"Id": "patient_id", "BIRTHDATE": "birth_date", "DEATHDATE": "death_date",
                 "MARITAL": "marital", "RACE": "race", "ETHNICITY": "ethnicity",
                 "GENDER": "gender", "COUNTY": "county",
                 "HEALTHCARE_EXPENSES": "healthcare_expenses",
                 "HEALTHCARE_COVERAGE": "healthcare_coverage"},
    },
    "encounters": {
        "file": "encounters.csv",
        "cols": {"Id": "encounter_id", "PATIENT": "patient_id", "START": "start_ts", "STOP": "stop_ts",
                 "ENCOUNTERCLASS": "encounter_class", "CODE": "code", "DESCRIPTION": "description",
                 "BASE_ENCOUNTER_COST": "base_cost", "TOTAL_CLAIM_COST": "total_claim_cost",
                 "PAYER_COVERAGE": "payer_coverage", "REASONCODE": "reason_code",
                 "REASONDESCRIPTION": "reason_desc"},
    },
    "conditions": {
        "file": "conditions.csv",
        "cols": {"PATIENT": "patient_id", "ENCOUNTER": "encounter_id", "START": "start_date",
                 "STOP": "stop_date", "CODE": "code", "DESCRIPTION": "description"},
    },
    "claims": {
        "file": "claims.csv",
        "cols": {"Id": "claim_id", "PATIENTID": "patient_id", "APPOINTMENTID": "encounter_id",
                 "SERVICEDATE": "service_date", "DIAGNOSIS1": "diagnosis1",
                 "STATUS1": "status_primary", "STATUSP": "status_patient",
                 "OUTSTANDING1": "outstanding_primary", "OUTSTANDINGP": "outstanding_patient",
                 "HEALTHCARECLAIMTYPEID1": "claim_type"},
    },
}


def load_table(conn, table, spec):
    df = pd.read_csv(RAW / spec["file"], usecols=list(spec["cols"]), dtype=str)
    df = df.rename(columns=spec["cols"])[list(spec["cols"].values())]
    buf = io.StringIO()
    df.to_csv(buf, index=False, header=False)
    buf.seek(0)
    with conn.cursor() as cur:
        cur.copy_expert(
            f"COPY hc.{table} ({', '.join(df.columns)}) FROM STDIN WITH (FORMAT csv, NULL '')", buf)
    conn.commit()
    print(f"  loaded hc.{table:<11} {len(df):>7,} rows")


def main():
    conn = connect()
    print("Creating schema ...")
    run_sql_file(conn, "01_schema.sql")

    print("Loading CSVs ...")
    for table, spec in TABLES.items():
        load_table(conn, table, spec)

    print("Running data-quality checks ...")
    report = query_df(conn, (SQL / "02_quality_checks.sql").read_text())
    report["failed_pct"] = (100 * report.failed_rows / report.total_rows.clip(lower=1)).round(2)
    report["status"] = report.failed_rows.map(lambda n: "PASS" if n == 0 else "FAIL")
    report.to_csv(OUT / "quality_report.csv", index=False)
    print(report.to_string(index=False))

    # Relational failures block the pipeline; completeness/validity issues are reported only.
    blocking = report[(report.check_type == "relational") & (report.status == "FAIL")]
    if len(blocking):
        sys.exit("Relational checks failed - fix the data before adding foreign keys.")

    print("Adding foreign keys and indexes ...")
    run_sql_file(conn, "03_constraints.sql")
    conn.close()
    print("Done.")


if __name__ == "__main__":
    main()
