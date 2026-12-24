import mlflow
from mlflow import MlflowClient

mlflow.set_tracking_uri("http://127.0.0.1:5000")

client = MlflowClient()

versions = client.search_model_versions("name='fraude'")

for v in versions:
    print("Version:", v.version)
    print("Run ID:", v.run_id)
    print("Source:", v.source)
    print("---")