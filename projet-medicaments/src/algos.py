from sklearn.pipeline import Pipeline
from sklearn.impute import SimpleImputer
from sklearn.preprocessing import StandardScaler
from sklearn.linear_model import LogisticRegression
from sklearn.svm import LinearSVC
from sklearn.neighbors import KNeighborsClassifier
from sklearn.tree import DecisionTreeClassifier
from sklearn.ensemble import HistGradientBoostingClassifier

ESTIMATORS = {
    "logistic_regression": LogisticRegression,
    "linear_svc": LinearSVC,
    "knn": KNeighborsClassifier,
    "decision_tree": DecisionTreeClassifier,
    "hist_gradient_boosting": HistGradientBoostingClassifier,
}

# Modeles sensibles a l'echelle des variables (distances / gradients)
NEEDS_SCALING = {"logistic_regression", "linear_svc", "knn"}

FAMILLES = {
    "logistic_regression": "lineaire",
    "linear_svc": "svm",
    "knn": "plus proches voisins",
    "decision_tree": "arbre",
    "hist_gradient_boosting": "boosting",
}


def build_model(name, hyperparameters=None):
    """Pipeline sklearn : imputation, mise a l'echelle si necessaire, classifieur.
    Tout est appris sur le train uniquement (pas de fuite vers le test)."""
    hp = (hyperparameters or {}).get(name, {})
    steps = [("imputer", SimpleImputer(strategy="median"))]
    if name in NEEDS_SCALING:
        steps.append(("scaler", StandardScaler()))
    steps.append(("classifier", ESTIMATORS[name](**hp)))
    return Pipeline(steps)
