# Healthcare Utilization & Risk Analytics

**Python · SQL · PostgreSQL · scikit-learn · Power BI**

The project predicts which patients will be **high utilizers next year**, meaning they fall in the top 20% by healthcare cost. It uses **Synthea** synthetic EHR and claims data, so there is no real patient data and no PHI. Direct identifiers such as SSN, names and address are also dropped at load time.

## The question

> Using a patient's last two years of visits, claims and chronic conditions, can we flag who will be expensive next year, so a care-management team can reach them early?

## Pipeline

```
data/raw/*.csv  (Synthea: patients, encounters, conditions, claims)
      │
      ▼  src/load.py        → sql/01_schema.sql         4 tables in PostgreSQL (schema hc)
      │                     → sql/02_quality_checks.sql 15 completeness / relational / validity checks
      │                     → sql/03_constraints.sql    foreign keys added only after the checks pass
      ▼  src/features.py    → sql/04_features.sql       one row per patient (hc.patient_features)
      ▼  src/train.py       → naive rule vs Logistic Regression vs Random Forest
      │                       scores written to hc.patient_risk_scores
      ▼  src/export_powerbi.py → sql/05_powerbi_views.sql  views + CSVs in powerbi/data/
```

To run everything with one command:

```bash
./run_all.sh
```

## Data

| Table | Rows |
|---|---|
| patients | 1,163 |
| encounters | 61,459 |
| conditions | 38,094 |
| claims | 117,889 |

Source: Synthea sample CSV, Nov 2021 release (Massachusetts). All 15 quality checks pass. The results are in `outputs/quality_report.csv`.

## Design (the part interviewers ask about)

- **Time split to avoid leakage.** Features come only from **2018–2019**. The index date is **1 Jan 2020**, and the label comes from **2020**.
- **Cohort.** The cohort is patients who were alive on the index date and had at least one visit in the lookback window. That gives **969 patients**.
- **Label.** `high_utilizer = 1` means the patient is in the top 20% of 2020 total claim cost, which works out to at least $14.6k. That gives 194 positives.
- **Features (24).** These are age and sex, visit counts by type (wellness, ambulatory, outpatient, urgent care, ED, inpatient), visits in the last 12 months, days since the last visit, prior cost and out-of-pocket cost, claim counts, the number of active chronic disorders, and flags for diabetes, hypertension, CKD, heart disease, COPD, asthma, cancer and obesity.
- **Baseline first.** Before any model, a naive rule ranks patients by last year's cost. A model is only worth having if it beats that rule.
- **Honest scoring.** Every patient's final risk score is an **out-of-fold** prediction, so no patient is scored by a model that saw them in training.

## Results (25% held-out test set)

| Model | ROC-AUC | PR-AUC | Precision @ top 20% | 5-fold CV AUC |
|---|---|---|---|---|
| Naive rule (prior cost) | 0.754 | 0.517 | 0.51 | – |
| Logistic Regression | 0.764 | 0.500 | 0.45 | 0.758 |
| **Random Forest** | **0.808** | **0.590** | **0.53** | **0.785** |

Risk tiers on all 969 patients use out-of-fold Random Forest scores:

| Tier | Patients | Actually became high utilizers |
|---|---|---|
| High (top 20%) | 194 | **46%** |
| Medium | 291 | 24% |
| Low | 484 | 7% |

The High tier is **6.4× more likely** than the Low tier to become a high utilizer. The top drivers are prior cost, out-of-pocket cost, age, claim volume, recency of the last visit and institutional claims.

![ROC](outputs/roc_curve.png)

## Power BI dashboard

Power BI Desktop runs only on Windows. Build the dashboard on a Windows machine or a college lab PC.

1. **Get Data → Text/CSV** and load every file in `powerbi/data/`. You can also use **Get Data → PostgreSQL** with the database `healthcare_risk` and the views `hc.v_*`.
2. **Model view:** create the relationships `dim_patient[patient_id]` 1→* `fact_encounters[patient_id]` and `dim_patient[patient_id]` 1→1 `patient_risk[patient_id]`.
3. Add these measures:

```DAX
Active Patients      = DISTINCTCOUNT(fact_encounters[patient_id])
Encounters           = COUNTROWS(fact_encounters)
ED Visits per 1000   = DIVIDE(CALCULATE([Encounters], fact_encounters[encounter_class] = "emergency"), [Active Patients]) * 1000
Admissions per 1000  = DIVIDE(CALCULATE([Encounters], fact_encounters[encounter_class] = "inpatient"), [Active Patients]) * 1000
Cost per Patient     = DIVIDE(SUM(fact_encounters[total_claim_cost]), [Active Patients])
Payer Coverage %     = DIVIDE(SUM(fact_encounters[payer_coverage]), SUM(fact_encounters[total_claim_cost]))
High-Risk Patients   = CALCULATE(COUNTROWS(patient_risk), patient_risk[risk_tier] = "High")
```

4. Build three pages:
   - **Utilization:** KPI cards for the measures above, a line chart of encounter_year by Cost per Patient, a bar chart of encounters by encounter_class, and slicers for age_band and gender.
   - **Risk:** a donut of patients by risk_tier, a table of the top 25 patients by risk_score with their conditions, and a bar chart of `feature_importance` (feature, rf_importance).
   - **Data Quality & Model:** a table of `quality_report` and a table of `model_metrics`.

`powerbi/data/kpi_yearly.csv` has the same KPIs precomputed in SQL. Use it to check that the DAX numbers match.

> The 2021 figures are partial because the data ends in November 2021.

## Limitations (say these before they ask)

- The data is synthetic. Synthea's cost patterns are simpler than real claims, so these AUCs do not transfer to real-world performance.
- There are about 1,000 patients, which is small. That is why the project reports 5-fold CV and not just one split.
- Race is kept for dashboard slicing but is not used as a model feature.

## Folder layout

```
sql/        01_schema → 02_quality_checks → 03_constraints → 04_features → 05_powerbi_views
src/        db.py, load.py, features.py, train.py, export_powerbi.py
data/raw/   Synthea CSVs (4 tables)
outputs/    quality_report, patient_features, model_metrics, feature_importance, risk scores, roc_curve.png
powerbi/data/  CSVs ready for Power BI
```
