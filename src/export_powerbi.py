"""Step 4: create the Power BI views and export them as CSVs to powerbi/data/."""
from db import OUT, ROOT, connect, query_df, run_sql_file

PBI = ROOT / "powerbi" / "data"
PBI.mkdir(parents=True, exist_ok=True)

VIEWS = ["v_dim_patient", "v_fact_encounters", "v_patient_risk", "v_kpi_yearly"]


def main():
    conn = connect()
    run_sql_file(conn, "05_powerbi_views.sql")
    for v in VIEWS:
        df = query_df(conn, f"SELECT * FROM hc.{v}")
        df.to_csv(PBI / f"{v.removeprefix('v_')}.csv", index=False)
        print(f"  powerbi/data/{v.removeprefix('v_')}.csv  {len(df):,} rows")
    # model metrics and quality report also go to Power BI
    for name in ["model_metrics.csv", "quality_report.csv", "feature_importance.csv"]:
        (PBI / name).write_text((OUT / name).read_text())
    print("\nYearly KPIs:")
    print(query_df(conn, "SELECT * FROM hc.v_kpi_yearly").to_string(index=False))
    conn.close()


if __name__ == "__main__":
    main()
