import mlflow
from mlflow.tracking import MlflowClient

mlflow.set_tracking_uri("http://127.0.0.1:5000")
c = MlflowClient()
for v in c.search_model_versions("name='medicament-generique'"):
    print("v" + v.version, v.source)
