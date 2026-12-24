import h2o, pandas as pd, shap
import matplotlib; matplotlib.use('Agg')
import matplotlib.pyplot as plt
from h2o.automl import H2OAutoML
from sklearn.model_selection import train_test_split
h2o.init(url='http://127.0.0.1:54321')
df = pd.read_csv('data/transactions.csv')
tr, te = train_test_split(df, test_size=0.25, random_state=42)
htr, hte = h2o.H2OFrame(tr), h2o.H2OFrame(te)
for f in (htr, hte): f['fraude'] = f['fraude'].asfactor()
aml = H2OAutoML(max_models=10, seed=42, exclude_algos=['DeepLearning'], sort_metric='AUC')
aml.train(y='fraude', training_frame=htr)
gbm = aml.get_best_model(algorithm='gbm')
print('modele explique :', gbm.model_id)
print(gbm.varimp(use_pandas=True)[['variable', 'scaled_importance']].round(3).to_string(index=False))
cas = h2o.H2OFrame(pd.DataFrame([{'montant': 1800.0, 'anciennete': 30, 'freq_24h': 4, 'nuit': 1}]))
contrib = gbm.predict_contributions(cas).as_data_frame().round(3)
print('Mme Benali (log-cote) :', contrib.iloc[0].to_dict())
print('P(fraude) =', round(gbm.predict(cas).as_data_frame()['p1'][0], 3))
c = gbm.predict_contributions(hte.drop('fraude')).as_data_frame()
X = te.drop(columns='fraude')
e = shap.Explanation(values=c[X.columns].values, base_values=c['BiasTerm'].values, data=X.values,
                     feature_names=list(X.columns))
shap.plots.beeswarm(e, show=False); plt.savefig('reports/h2o_shap.png', dpi=110, bbox_inches='tight')
print('graphique ecrit')
