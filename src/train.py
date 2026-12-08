"""Step 3: train baseline classifiers that flag next-year high-utilization risk.

Compares three things on the same held-out test set:
  1. Naive rule      - rank patients by last two years' cost (what you'd do without a model)
  2. Logistic Regression
  3. Random Forest
Then scores every patient with out-of-fold predictions and writes the scores back to PostgreSQL.
"""
import io

import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt
import numpy as np
import pandas as pd
from sklearn.ensemble import RandomForestClassifier
from sklearn.linear_model import LogisticRegression
from sklearn.metrics import average_precision_score, roc_auc_score, roc_curve
from sklearn.model_selection import StratifiedKFold, cross_val_predict, cross_val_score, train_test_split
from sklearn.pipeline import make_pipeline
from sklearn.preprocessing import FunctionTransformer, StandardScaler

from db import OUT, connect, query_df

FEATURES = [
    "age_at_index", "is_female",
    "enc_total", "enc_wellness", "enc_ambulatory", "enc_outpatient", "enc_urgentcare",
    "enc_emergency", "enc_inpatient", "enc_last_12m", "days_since_last_visit",
    "cost_total", "cost_out_of_pocket", "claims_count", "claims_institutional",
    "n_active_disorders", "has_diabetes", "has_hypertension", "has_ckd", "has_heart_disease",
    "has_copd", "has_asthma", "has_cancer", "has_obesity",
]
TARGET = "high_utilizer"
SEED = 42


def top_k_metrics(y_true, score, k=0.20):
    """Precision and recall if care managers review only the top k% highest-risk patients."""
    n = int(np.ceil(k * len(score)))
    top = np.argsort(-np.asarray(score))[:n]
    hits = np.asarray(y_true)[top].sum()
    return hits / n, hits / np.asarray(y_true).sum()


def main():
    conn = connect()
    df = query_df(conn, "SELECT * FROM hc.patient_features").astype({c: float for c in FEATURES})
    X, y = df[FEATURES], df[TARGET].astype(int)

    X_tr, X_te, y_tr, y_te, id_tr, id_te = train_test_split(
        X, y, df.patient_id, test_size=0.25, stratify=y, random_state=SEED)

    models = {
        # log1p tames the long tail of counts and costs before scaling
        "Logistic Regression": make_pipeline(
            FunctionTransformer(np.log1p), StandardScaler(),
            LogisticRegression(max_iter=2000, class_weight="balanced")),
        "Random Forest": RandomForestClassifier(
            n_estimators=300, min_samples_leaf=5, class_weight="balanced", random_state=SEED),
    }

    rows, curves = [], {}
    cv = StratifiedKFold(n_splits=5, shuffle=True, random_state=SEED)

    # 1. Naive rule: last two years' cost
    naive = X_te["cost_total"]
    p20, r20 = top_k_metrics(y_te, naive)
    rows.append({"model": "Naive rule (prior cost)", "test_roc_auc": roc_auc_score(y_te, naive),
                 "test_pr_auc": average_precision_score(y_te, naive),
                 "precision_top20": p20, "recall_top20": r20, "cv5_roc_auc": np.nan})
    curves["Naive rule (prior cost)"] = roc_curve(y_te, naive)

    # 2-3. Models
    for name, model in models.items():
        model.fit(X_tr, y_tr)
        prob = model.predict_proba(X_te)[:, 1]
        p20, r20 = top_k_metrics(y_te, prob)
        cv_auc = cross_val_score(model, X, y, cv=cv, scoring="roc_auc").mean()
        rows.append({"model": name, "test_roc_auc": roc_auc_score(y_te, prob),
                     "test_pr_auc": average_precision_score(y_te, prob),
                     "precision_top20": p20, "recall_top20": r20, "cv5_roc_auc": cv_auc})
        curves[name] = roc_curve(y_te, prob)

    metrics = pd.DataFrame(rows).round(3)
    metrics.to_csv(OUT / "model_metrics.csv", index=False)
    print("\nTest-set results (base rate = %.0f%% high utilizers)" % (100 * y.mean()))
    print(metrics.to_string(index=False))

    # Feature importance (Random Forest) and coefficients (Logistic Regression)
    rf = models["Random Forest"]
    lr = models["Logistic Regression"][-1]
    imp = pd.DataFrame({"feature": FEATURES,
                        "rf_importance": rf.feature_importances_.round(4),
                        "lr_coefficient": lr.coef_[0].round(3)}
                       ).sort_values("rf_importance", ascending=False)
    imp.to_csv(OUT / "feature_importance.csv", index=False)
    print("\nTop 8 drivers (Random Forest):")
    print(imp.head(8).to_string(index=False))

    # ROC chart
    plt.figure(figsize=(5.5, 5))
    for name, (fpr, tpr, _) in curves.items():
        auc = metrics.loc[metrics.model == name, "test_roc_auc"].item()
        plt.plot(fpr, tpr, label=f"{name} (AUC {auc:.2f})")
    plt.plot([0, 1], [0, 1], "k--", lw=0.8)
    plt.xlabel("False positive rate"); plt.ylabel("True positive rate")
    plt.title("High-utilization risk - test set ROC"); plt.legend(loc="lower right", fontsize=8)
    plt.tight_layout(); plt.savefig(OUT / "roc_curve.png", dpi=150); plt.close()

    # Score every patient with out-of-fold probabilities (no patient is scored by a model that saw it)
    best_name = metrics.iloc[1:].sort_values("cv5_roc_auc", ascending=False).model.iloc[0]
    oof = cross_val_predict(models[best_name], X, y, cv=cv, method="predict_proba")[:, 1]
    pct = pd.Series(oof).rank(pct=True)
    scores = pd.DataFrame({
        "patient_id": df.patient_id,
        "risk_score": oof.round(4),
        "risk_tier": np.select([pct > 0.80, pct > 0.50], ["High", "Medium"], "Low"),
        "actual_high_utilizer": y,
        "model": best_name,
    })
    scores.to_csv(OUT / "patient_risk_scores.csv", index=False)

    with conn.cursor() as cur:
        cur.execute("""DROP TABLE IF EXISTS hc.patient_risk_scores;
                       CREATE TABLE hc.patient_risk_scores (
                           patient_id TEXT PRIMARY KEY REFERENCES hc.patients,
                           risk_score NUMERIC(6,4), risk_tier TEXT,
                           actual_high_utilizer INT, model TEXT);""")
        buf = io.StringIO(); scores.to_csv(buf, index=False, header=False); buf.seek(0)
        cur.copy_expert("COPY hc.patient_risk_scores FROM STDIN WITH (FORMAT csv)", buf)
    conn.commit(); conn.close()
    print(f"\nScored {len(scores):,} patients with {best_name} -> hc.patient_risk_scores")


if __name__ == "__main__":
    main()
