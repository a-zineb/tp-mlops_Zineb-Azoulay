from pathlib import Path
import sys
import joblib
import pandas as pd
import yaml
import mlflow
from mlflow.models import infer_signature

ROOT = Path(__file__).resolve().parent
sys.path.insert(0, str(ROOT / "src"))
import prepare
import train_model
import evaluate


def load_params():
    with open(ROOT / "params.yaml", encoding="utf-8-sig") as f:
        return yaml.safe_load(f)


def main():
    params = load_params()
    threshold = float(params["f1_threshold"])
    algo = params["algorithm"]

    mlflow.set_tracking_uri(params["mlflow"]["tracking_uri"])
    mlflow.set_experiment(params["experiments"]["pipeline"])

    with mlflow.start_run(run_name=f"pipeline_{algo}"):
        mlflow.set_tags({
            "dataset": params["data"]["dataset_name"],
            "source": params["data"]["source"],
        })
        mlflow.log_params({
            "algorithm": algo,
            "f1_threshold": threshold,
            "test_size": params["test_size"],
            "random_state": params["random_state"],
            **{f"hp_{k}": v for k, v in params["hyperparameters"].get(algo, {}).items()},
        })

        # Etape 1 : preparation
        with mlflow.start_run(run_name="1_prepare", nested=True):
            info = prepare.run(params)
            mlflow.log_params({"n_features": info["n_features"]})
            mlflow.log_metrics({"n_train": info["n_train"], "n_test": info["n_test"]})
        mlflow.log_params({"n_features": info["n_features"]})

        # Etape 2 : entrainement
        with mlflow.start_run(run_name="2_train", nested=True):
            info_train = train_model.run(params)
            mlflow.log_param("algorithm", algo)
            mlflow.log_metric("duration_seconds", info_train["duration_seconds"])

        # Etape 3 : evaluation
        with mlflow.start_run(run_name="3_evaluate", nested=True):
            metrics = evaluate.run(params)
            mlflow.log_metrics(metrics)

        # Resultats sur le run parent
        mlflow.log_metrics(metrics)
        mlflow.log_metric("duration_seconds", info_train["duration_seconds"])
        mlflow.log_artifact(str(ROOT / "reports" / "confusion_matrix.png"))
        mlflow.log_artifact(str(ROOT / "reports" / "metrics.json"))

        # Regle de validation
        f1 = metrics["f1_generique"]
        if f1 < threshold:
            mlflow.set_tag("validation", "refuse")
            print(f"MODELE REFUSE : F1={f1:.4f} < seuil {threshold:.2f} ({algo}). Aucun enregistrement.")
            raise SystemExit(1)

        mlflow.set_tag("validation", "accepte")
        model = joblib.load(ROOT / "models" / "model.joblib")
        test = pd.read_csv(ROOT / "data" / "prepare" / "test.csv")
        X_test = test.drop(columns=["cible"]).astype("float64")
        signature = infer_signature(X_test, model.predict(X_test))
        mlflow.sklearn.log_model(
            model,
            name="model",
            signature=signature,
            input_example=X_test.head(3),
            registered_model_name=params["model"]["registered_name"],
            skops_trusted_types=[
                "numpy.dtype",
                "sklearn.tree._tree.Tree",
                "sklearn.ensemble._hist_gradient_boosting.predictor.TreePredictor",
            ],
        )
        print(f"MODELE ACCEPTE : F1={f1:.4f} >= seuil {threshold:.2f} ({algo}). "
              f"Enregistre sous '{params['model']['registered_name']}'.")


if __name__ == "__main__":
    main()


