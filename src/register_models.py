import mlflow
from mlflow import MlflowClient

mlflow.set_tracking_uri("http://127.0.0.1:5000")

client = MlflowClient()

runs = [
    ("74addc4e4828447f803333803af1776a", 0.8669),  # rf-500-16
    ("46d9d5c2d3154c64add5a5557c8a1001", 0.8636),  # rf-300-12
    ("72bee5474bab417ba97d81f8f8054e7d", 0.8549),  # rf-200-8
]

model_name = "fraude"

for run_id, f1 in runs:
    model_uri = f"runs:/{run_id}/model"

    result = mlflow.register_model(
        model_uri=model_uri,
        name=model_name
    )

    print(f"F1={f1} -> version {result.version}")