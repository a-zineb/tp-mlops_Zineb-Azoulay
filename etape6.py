import mlflow, pandas as pd

mlflow.set_tracking_uri('http://127.0.0.1:5000')
m = mlflow.pyfunc.load_model('models:/fraude-tp1@production')
X = pd.DataFrame([{'montant': 8500.0, 'anciennete': 3, 'freq_24h': 9, 'nuit': 1}])
print('prediction:', m.predict(X))