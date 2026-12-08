"""Step 2: build the one-row-per-patient feature table (hc.patient_features) in SQL."""
from db import OUT, connect, query_df, run_sql_file


def main():
    conn = connect()
    print("Building hc.patient_features ...")
    run_sql_file(conn, "04_features.sql")

    df = query_df(conn, "SELECT * FROM hc.patient_features")
    df.to_csv(OUT / "patient_features.csv", index=False)
    print(f"  cohort size        : {len(df):,} patients")
    print(f"  high utilizers     : {int(df.high_utilizer.sum()):,} ({df.high_utilizer.mean():.0%})")
    print("  label cost cut-off : $%.0f" % df.loc[df.high_utilizer == 1, "outcome_cost"].min())
    conn.close()


if __name__ == "__main__":
    main()
