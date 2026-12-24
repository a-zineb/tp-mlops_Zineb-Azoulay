from pathlib import Path
import sys
import time
import yaml
import pandas as pd
import mlflow
from sklearn.model_selection import train_test_split
from sklearn.metrics import f1_score, precision_score, recall_score

sys.path.insert(0, str(Path(__file__).resolve().parent))
from features import load_raw, build_features
from algos import ESTIMATORS, FAMILLES, build_model

ROOT = Path(__file__).resolve().parents[1]
with open(ROOT / "params.yaml", encoding="utf-8-sig") as f:
    params = yaml.safe_load(f)

X, y = build_features(load_raw(ROOT / params["data"]["raw"]))
X_train, X_test, y_train, y_test = train_test_split(
    X, y, test_size=params["test_size"],
    random_state=params["random_state"], stratify=y
)
print(f"Train : {len(X_train)} lignes, test : {len(X_test)} lignes, {X.shape[1]} variables")

mlflow.set_tracking_uri(params["mlflow"]["tracking_uri"])
mlflow.set_experiment(params["experiments"]["exploration"])

results = []
for name in ESTIMATORS:
    model = build_model(name, params["hyperparameters"])
    with mlflow.start_run(run_name=name):
        start = time.perf_counter()
        model.fit(X_train, y_train)
        duration = time.perf_counter() - start
        pred = model.predict(X_test)

        f1 = f1_score(y_test, pred, pos_label=1)
        prec = precision_score(y_test, pred, pos_label=1, zero_division=0)
        rec = recall_score(y_test, pred, pos_label=1)

        mlflow.set_tags({
            "dataset": params["data"]["dataset_name"],
            "source": params["data"]["source"],
        })
        mlflow.log_params({
            "algorithm": name,
            "famille": FAMILLES[name],
            "n_features": X.shape[1],
            "test_size": params["test_size"],
            "random_state": params["random_state"],
            **{f"hp_{k}": v for k, v in params["hyperparameters"].get(name, {}).items()},
        })
        mlflow.log_metrics({
            "f1_generique": f1,
            "precision_generique": prec,
            "recall_generique": rec,
            "duration_seconds": duration,
        })
        results.append({"algorithme": name, "famille": FAMILLES[name],
                        "f1": round(f1, 4), "precision": round(prec, 4),
                        "rappel": round(rec, 4), "duree_s": round(duration, 3)})
        print(f"{name}: F1={f1:.4f} precision={prec:.4f} rappel={rec:.4f} duree={duration:.2f}s")

df = pd.DataFrame(results).sort_values("f1", ascending=False)
(ROOT / "reports").mkdir(exist_ok=True)
df.to_csv(ROOT / "reports" / "comparaison_modeles.csv", index=False)
print("\nComparaison finale :")
print(df.to_string(index=False))
