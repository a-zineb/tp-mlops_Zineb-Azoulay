from pathlib import Path
import json
import sys
import yaml
import mlflow
from mlflow.tracking import MlflowClient

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(Path(__file__).resolve().parent))
from features import load_raw, build_features

with open(ROOT / "params.yaml", encoding="utf-8-sig") as f:
    params = yaml.safe_load(f)

NAME = params["model"]["registered_name"]
TRUSTED = [
    "numpy.dtype",
    "sklearn.tree._tree.Tree",
    "sklearn.ensemble._hist_gradient_boosting.predictor.TreePredictor",
]

mlflow.set_tracking_uri(params["mlflow"]["tracking_uri"])
client = MlflowClient()

# 1. Lister les versions avec leur F1
rows = []
for v in client.search_model_versions(f"name='{NAME}'"):
    run = client.get_run(v.run_id)
    rows.append({
        "version": int(v.version),
        "algorithm": run.data.params.get("algorithm"),
        "f1": run.data.metrics["f1_generique"],
    })
rows.sort(key=lambda r: (-r["f1"], r["version"]))
print(f"Versions de '{NAME}' :")
for r in rows:
    print(f"  v{r['version']}  {r['algorithm']:<24} F1={r['f1']:.4f}")
if len(rows) < 2:
    raise SystemExit("Il faut au moins deux versions au registre.")
best, candidate = rows[0], rows[1]

# 2. Alias et description
client.set_registered_model_alias(NAME, "production", str(best["version"]))
client.set_registered_model_alias(NAME, "staging", str(candidate["version"]))
client.update_model_version(
    NAME, str(best["version"]),
    description=f"Meilleur modele ({best['algorithm']}), F1={best['f1']:.4f}, valide par la regle F1 >= {params['f1_threshold']}.",
)
print(f"\nAlias : production -> v{best['version']}, staging -> v{candidate['version']}")


def charger():
    """Charge le modele par son alias : ce code ne change jamais."""
    return mlflow.sklearn.load_model(f"models:/{NAME}@production")


# 3. Choisir deux vrais medicaments (un generique, un princeps) bien predits
raw = load_raw(ROOT / params["data"]["raw"])
X, y = build_features(raw)
ok = ~X.isna().any(axis=1)
Xo, yo = X[ok], y[ok]
pred_all = charger().predict(Xo)
i_g = Xo.index[(yo == 1) & (pred_all == 1)][0]
i_p = Xo.index[(yo == 0) & (pred_all == 0)][0]
sample = X.loc[[i_g, i_p]]
noms = raw.loc[[i_g, i_p], "NOM"].tolist()

payload = {"dataframe_split": {"columns": list(sample.columns), "data": sample.values.tolist()}}
(ROOT / "reports").mkdir(exist_ok=True)
with open(ROOT / "reports" / "requete_valide.json", "w", encoding="utf-8") as f:
    json.dump(payload, f)


def repondre(titre):
    mv = client.get_model_version_by_alias(NAME, "production")
    pred = charger().predict(sample).tolist()
    print(f"[{titre}] la version {mv.version} repond : {pred} pour {noms} (attendu : [1, 0])")


# 4. Prediction, promotion, retour arriere
repondre("Etat initial")
client.set_registered_model_alias(NAME, "production", str(candidate["version"]))
repondre("Apres promotion")
client.set_registered_model_alias(NAME, "production", str(best["version"]))
repondre("Apres retour arriere")
print("\nRequete valide ecrite dans reports/requete_valide.json")

