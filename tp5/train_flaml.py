from flaml import AutoML
import mlflow
import mlflow.sklearn
import pandas as pd
from sklearn.model_selection import train_test_split

# 1. Charger les données
df = pd.read_csv("data/transactions.csv")
X = df.drop(columns=["fraude"])
y = df["fraude"]

# Division train/test stratifiée (75% / 25%)
X_train, X_test, y_train, y_test = train_test_split(
    X, y, test_size=0.25, random_state=42, stratify=y
)

# 2. Initialiser et lancer FLAML SANS run MLflow actif pour éviter le bug d'auto-logging
automl = AutoML()
settings = {
    "task": "classification",
    "metric": "f1",
    "time_budget": 60,
    "estimator_list": ["lgbm", "rf", "xgboost", "lrl2"],
    "verbose": 2,
}

print("Lancement de l'optimisation AutoML (FLAML)...")
automl.fit(X_train=X_train, y_train=y_train, **settings)

# 3. Enregistrer proprement les résultats dans MLflow après l'entraînement
mlflow.set_experiment("fraude-flaml-experiment")

with mlflow.start_run():
  mlflow.log_params(automl.best_config)
  mlflow.log_metric("best_loss", automl.best_loss)

  # Enregistrement du modèle avec cloudpickle pour éviter l'erreur skops
  mlflow.sklearn.log_model(
      automl.model.estimator,
      "flaml_model",
      serialization_format="cloudpickle",
  )

print(f"\n[SUCCES] Meilleur modèle : {automl.best_estimator}")
print(f"Meilleurs hyperparamètres : {automl.best_config}")