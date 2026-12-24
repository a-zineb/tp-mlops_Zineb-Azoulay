from pathlib import Path
import json
import joblib
import pandas as pd
import yaml
import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt
from sklearn.metrics import (f1_score, precision_score, recall_score,
                             ConfusionMatrixDisplay)

ROOT = Path(__file__).resolve().parents[1]


def load_params():
    with open(ROOT / "params.yaml", encoding="utf-8-sig") as f:
        return yaml.safe_load(f)


def run(params):
    model = joblib.load(ROOT / "models" / "model.joblib")
    test = pd.read_csv(ROOT / "data" / "prepare" / "test.csv")
    X_test, y_test = test.drop(columns=["cible"]), test["cible"]
    pred = model.predict(X_test)
    metrics = {
        "f1_generique": float(f1_score(y_test, pred, pos_label=1)),
        "precision_generique": float(precision_score(y_test, pred, pos_label=1)),
        "recall_generique": float(recall_score(y_test, pred, pos_label=1)),
    }
    reports = ROOT / "reports"
    reports.mkdir(exist_ok=True)
    with open(reports / "metrics.json", "w", encoding="utf-8") as f:
        json.dump(metrics, f, indent=2)
    disp = ConfusionMatrixDisplay.from_predictions(
        y_test, pred, display_labels=["princeps", "generique"], cmap="Blues")
    disp.ax_.set_title(f"Matrice de confusion - {params['algorithm']}")
    plt.savefig(reports / "confusion_matrix.png", dpi=120, bbox_inches="tight")
    plt.close()
    print(f"Evaluation : F1={metrics['f1_generique']:.4f} "
          f"precision={metrics['precision_generique']:.4f} "
          f"rappel={metrics['recall_generique']:.4f}")
    return metrics


if __name__ == "__main__":
    run(load_params())
