from pathlib import Path
import sys
import yaml
from sklearn.model_selection import train_test_split

sys.path.insert(0, str(Path(__file__).resolve().parent))
from features import load_raw, build_features

ROOT = Path(__file__).resolve().parents[1]


def load_params():
    with open(ROOT / "params.yaml", encoding="utf-8-sig") as f:
        return yaml.safe_load(f)


def run(params):
    X, y = build_features(load_raw(ROOT / params["data"]["raw"]))
    X_train, X_test, y_train, y_test = train_test_split(
        X, y, test_size=params["test_size"],
        random_state=params["random_state"], stratify=y
    )
    out = ROOT / "data" / "prepare"
    out.mkdir(parents=True, exist_ok=True)
    X_train.assign(cible=y_train).to_csv(out / "train.csv", index=False)
    X_test.assign(cible=y_test).to_csv(out / "test.csv", index=False)
    print(f"Preparation : {len(X_train)} lignes d'entrainement, {len(X_test)} lignes de test, {X.shape[1]} variables")
    return {"n_train": len(X_train), "n_test": len(X_test), "n_features": X.shape[1]}


if __name__ == "__main__":
    run(load_params())
