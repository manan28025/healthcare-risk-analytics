"""Shared PostgreSQL connection. Change DB settings with environment variables."""
import os
from pathlib import Path

import psycopg2

ROOT = Path(__file__).resolve().parents[1]
RAW = ROOT / "data" / "raw"
SQL = ROOT / "sql"
OUT = ROOT / "outputs"
OUT.mkdir(exist_ok=True)


def connect():
    return psycopg2.connect(
        dbname=os.getenv("PGDATABASE", "healthcare_risk"),
        host=os.getenv("PGHOST", "localhost"),
        port=os.getenv("PGPORT", "5432"),
        user=os.getenv("PGUSER", os.getenv("USER")),
        password=os.getenv("PGPASSWORD"),
    )


def query_df(conn, sql):
    """Run a SELECT and return a pandas DataFrame."""
    import pandas as pd
    with conn.cursor() as cur:
        cur.execute(sql)
        cols = [c.name for c in cur.description]
        return pd.DataFrame(cur.fetchall(), columns=cols)


def run_sql_file(conn, name):
    with conn.cursor() as cur:
        cur.execute((SQL / name).read_text())
    conn.commit()
