import mlflow
from mlflow import MlflowClient

mlflow.set_tracking_uri("http://127.0.0.1:5000")

c = MlflowClient()

# Promotion temporaire : production -> version 2
c.set_registered_model_alias("fraude", "production", 2)

# Chargement via l'alias production
m = mlflow.sklearn.load_model("models:/fraude@production")

print("Prediction avec production ->", m.predict([[8500, 36, 5, 1]]))

# Rollback : production -> version 1
c.set_registered_model_alias("fraude", "production", 1)

# Rechargement via le même alias
m = mlflow.sklearn.load_model("models:/fraude@production")

print("Prediction après rollback ->", m.predict([[8500, 36, 5, 1]]))