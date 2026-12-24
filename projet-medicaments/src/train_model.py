from pathlib import Path
import sys
import time
import joblib
import pandas as pd
import yaml

sys.path.insert(0, str(Path(__file__).resolve().parent))
from algos import build_model

ROOT = Path(__file__).resolve().parents[1]


def load_params():
    with open(ROOT / "params.yaml", encoding="utf-8-sig") as f:
        return yaml.safe_load(f)


def run(params):
    train = pd.read_csv(ROOT / "data" / "prepare" / "train.csv")
    X_train, y_train = train.drop(columns=["cible"]), train["cible"]
    name = params["algorithm"]
    model = build_model(name, params["hyperparameters"])
    start = time.perf_counter()
    model.fit(X_train, y_train)
    duration = time.perf_counter() - start
    (ROOT / "models").mkdir(exist_ok=True)
    joblib.dump(model, ROOT / "models" / "model.joblib")
    print(f"Entrainement : {name} entraine en {duration:.2f}s, modele ecrit dans models/model.joblib")
    return {"algorithm": name, "duration_seconds": duration}


if __name__ == "__main__":
    run(load_params())
