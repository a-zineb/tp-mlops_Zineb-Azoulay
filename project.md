# Documentation du projet MLOps

## 1. Présentation générale

Ce projet est un TP MLOps consacré à la détection de transactions frauduleuses. Il met en place une chaîne complète de machine learning :

1. génération d'un jeu de données synthétique ;
2. préparation et séparation des données en ensembles d'entraînement et de test ;
3. entraînement d'un classifieur `RandomForestClassifier` ;
4. évaluation avec les métriques F1, précision et rappel ;
5. production d'une matrice de confusion ;
6. suivi des expériences avec MLflow ;
7. validation automatique du modèle selon un seuil F1 ;
8. enregistrement et promotion du modèle dans le registre MLflow ;
9. chargement d'un modèle en production pour effectuer une prédiction.

Le cas métier simulé est le suivant : à partir de caractéristiques d'une transaction, le modèle estime si celle-ci est frauduleuse (`1`) ou non frauduleuse (`0`).

## 2. Objectifs du projet

### Objectif principal

Construire un pipeline reproductible permettant de transformer des données brutes en un modèle de détection de fraude évalué, suivi et éventuellement déployé.

### Objectifs pédagogiques

- comprendre les étapes d'un cycle de vie ML ;
- séparer les responsabilités entre génération, préparation, entraînement et évaluation ;
- paramétrer l'expérience dans `params.yaml` ;
- comparer plusieurs configurations de forêt aléatoire avec MLflow ;
- automatiser l'exécution des étapes ;
- conserver les métriques et les visualisations ;
- refuser automatiquement un modèle insuffisamment performant ;
- publier un modèle accepté dans le registre MLflow ;
- réutiliser un modèle enregistré pour réaliser une prédiction.

## 3. Données utilisées

Le fichier `data/transactions.csv` contient 5 000 transactions synthétiques. Les variables explicatives sont :

| Colonne | Description |
|---|---|
| `montant` | montant de la transaction |
| `anciennete` | ancienneté simulée, en mois |
| `freq_24h` | fréquence de transactions sur les dernières 24 heures |
| `nuit` | indicateur binaire signalant une transaction nocturne |
| `fraude` | variable cible : `0` ou `1` |

Les données sont produites aléatoirement avec une graine fixe (`7`). La cible est calculée à partir d'un score combinant le montant, l'ancienneté, la fréquence, l'indicateur nocturne et un bruit aléatoire.

La préparation utilise :

- `75 %` des lignes pour l'entraînement ;
- `25 %` des lignes pour le test ;
- une graine de séparation égale à `42`.

## 4. Architecture fonctionnelle

```text
donnees.py
    |
    v
data/transactions.csv
    |
    v
src/preparer.py
    |
    +--> data/prepare/train.csv
    +--> data/prepare/test.csv
              |
              v
       src/entrainer.py
              |
              v
       models/model.pkl
              |
              v
        src/evaluer.py
              |
              +--> reports/metrics.json
              +--> reports/confusion.png
              |
              v
          pipeline.py
              |
              +--> MLflow : paramètres, métriques, artefacts
              +--> registre du modèle si F1 >= seuil
```

Une seconde voie expérimentale est disponible avec `src/train.py` et `un_tp1.ps1`. Elle entraîne plusieurs forêts aléatoires directement à partir du fichier source et enregistre les expériences dans MLflow.

## 5. Rôle de chaque fichier et dossier

### Fichiers Python à la racine

#### `donnees.py`

Génère le jeu de données synthétique :

- crée 5 000 observations ;
- génère les variables `montant`, `anciennete`, `freq_24h` et `nuit` ;
- calcule l'étiquette `fraude` ;
- écrit le résultat dans `data/transactions.csv`.

La graine aléatoire fixe permet de reproduire les mêmes données lors de chaque exécution.

#### `pipeline.py`

Orchestre le pipeline principal TP2 :

- charge les paramètres depuis `params.yaml` ;
- configure MLflow et l'expérience `tp2-pipeline` ;
- exécute successivement `preparer.py`, `entrainer.py` et `evaluer.py` ;
- crée des runs MLflow imbriqués pour chaque étape ;
- récupère les métriques ;
- journalise les paramètres, les métriques et la matrice de confusion ;
- compare le score F1 au seuil de validation ;
- enregistre le modèle dans MLflow si le seuil est atteint ;
- arrête le pipeline avec une erreur si le modèle est refusé.

#### `etape6.py`

Teste l'utilisation d'un modèle déjà enregistré dans MLflow :

- se connecte au serveur MLflow local `http://127.0.0.1:5000` ;
- charge le modèle `fraude-tp1` avec l'alias `production` ;
- construit une transaction d'exemple ;
- affiche la prédiction du modèle.

Ce fichier correspond à une étape de consommation/inférence du modèle, et non à son entraînement.

#### `registre.py`

Publie un modèle dans le registre MLflow à partir d'un identifiant de run :

- référence un artefact `model` d'un run existant ;
- crée une version du modèle `fraude-tp1` ;
- associe l'alias `production` à cette version.

L'identifiant `RUN_ID` est actuellement codé en dur. Il doit être remplacé lorsqu'un autre run doit être promu.

### Scripts dans `src/`

#### `src/preparer.py`

Prépare les données pour l'entraînement :

- lit `data/transactions.csv` ;
- sépare les données avec `train_test_split` ;
- crée le dossier `data/prepare` si nécessaire ;
- écrit `train.csv` et `test.csv`.

Les paramètres sont lus dans la section `preparation` de `params.yaml`.

#### `src/entrainer.py`

Entraîne le modèle principal du pipeline :

- lit les paramètres `n_estimators` et `max_depth` ;
- charge `data/prepare/train.csv` ;
- sépare les variables explicatives de la cible `fraude` ;
- entraîne un `RandomForestClassifier` ;
- sauvegarde le modèle dans `models/model.pkl`.

Ce script est utilisé par `pipeline.py`.

#### `src/evaluer.py`

Évalue le modèle entraîné :

- charge `data/prepare/test.csv` ;
- charge `models/model.pkl` ;
- produit les prédictions ;
- calcule le F1, la précision et le rappel ;
- écrit les scores dans `reports/metrics.json` ;
- génère `reports/confusion.png`.

Le backend graphique Matplotlib est forcé à `Agg`, ce qui permet de produire l'image sans interface graphique.

#### `src/train.py`

Réalise une expérience MLflow indépendante du pipeline principal :

- accepte `n_estimators` et `max_depth` en arguments de ligne de commande ;
- utilise respectivement `300` et `12` par défaut ;
- lit directement `data/transactions.csv` ;
- réalise sa propre séparation entraînement/test ;
- entraîne un `RandomForestClassifier` ;
- active l'autologging MLflow avec `mlflow.sklearn.autolog()` ;
- journalise la métrique `f1_test`.

Ce script sert principalement à comparer plusieurs configurations d'hyperparamètres.

### Configuration et exécution

#### `params.yaml`

Centralise les paramètres du projet :

```yaml
preparation:
  test_size: 0.25
  random_state: 42
entrainement:
  n_estimators: 300
  max_depth: 12
validation:
  seuil_f1: 0.82
```

- `preparation` contrôle la séparation des données ;
- `entrainement` contrôle la taille et la profondeur de la forêt ;
- `validation` définit le score minimal accepté.

#### `MLproject`

Décrit le projet pour MLflow Projects. Le point d'entrée `main` exécute :

```text
python pipeline.py
```

#### `un_tp1.ps1`

Script PowerShell qui rejoue l'expérience TP1 en une commande :

1. génère les données avec `donnees.py` ;
2. exécute cinq entraînements avec différentes configurations ;
3. affiche l'adresse du serveur MLflow à consulter.

Les configurations testées sont :

| Nombre d'arbres | Profondeur maximale |
|---:|---:|
| 100 | 4 |
| 200 | 8 |
| 300 | 12 |
| 500 | 16 |
| 600 | 24 |

#### `.dvcignore`

Fichier de configuration de DVC. Il contient actuellement uniquement le commentaire standard et ne définit pas de règle d'exclusion personnalisée.

### Données, modèles et résultats

#### `data/transactions.csv`

Jeu de données source généré par `donnees.py`. Le fichier est suivi par DVC via `data/transactions.csv.dvc`.

#### `data/transactions.csv.dvc`

Métadonnées DVC associées au fichier de données source. Elles permettent de versionner le fichier indépendamment du code.

#### `data/prepare/train.csv`

Sous-ensemble d'entraînement produit par `src/preparer.py`.

#### `data/prepare/test.csv`

Sous-ensemble de test produit par `src/preparer.py`.

#### `models/model.pkl`

Modèle sérialisé avec Joblib. Il est produit par `src/entrainer.py` et rechargé par `src/evaluer.py` et `pipeline.py`.

#### `reports/metrics.json`

Résultats numériques de l'évaluation. Dans l'état observé du projet :

- F1 : `0.9223` ;
- précision : `0.9177` ;
- rappel : `0.9269`.

Le F1 est supérieur au seuil configuré de `0.82`, donc le modèle satisfait la règle d'acceptation.

#### `reports/confusion.png`

Matrice de confusion générée à partir des prédictions sur l'ensemble de test. Elle permet de visualiser les vrais positifs, vrais négatifs, faux positifs et faux négatifs.

#### `mlflow.db`

Base SQLite locale utilisée pour stocker les informations de suivi MLflow selon la configuration locale du projet.

#### `mlartifacts/`

Dossier contenant les artefacts MLflow générés par les expériences : modèles, graphiques et autres fichiers suivis.

#### `.venv/`

Environnement virtuel Python local. Il contient les dépendances installées pour exécuter le projet et ne constitue pas du code métier.

## 6. Technologies et bibliothèques

- Python ;
- pandas : lecture et manipulation des données ;
- NumPy : génération aléatoire des données ;
- scikit-learn : séparation des données, modèle et métriques ;
- Joblib : sérialisation du modèle ;
- PyYAML : lecture de `params.yaml` ;
- Matplotlib : génération de la matrice de confusion ;
- MLflow : suivi des expériences, journalisation, registre et chargement des modèles ;
- DVC : versionnement du jeu de données ;
- PowerShell : automatisation de l'expérience TP1.

## 7. Déroulement recommandé

### 7.1 Lancer le serveur MLflow

Depuis le dossier du projet, le serveur doit être disponible à l'adresse configurée par les scripts :

```powershell
mlflow server --host 127.0.0.1 --port 5000 `
  --backend-store-uri sqlite:///mlflow.db `
  --default-artifact-root ./mlartifacts
```

L'interface est ensuite accessible sur `http://127.0.0.1:5000`.

### 7.2 Générer les données

```powershell
python donnees.py
```

### 7.3 Exécuter le pipeline principal

```powershell
python pipeline.py
```

Le pipeline accepte le modèle seulement si :

```text
F1 >= 0.82
```

### 7.4 Comparer plusieurs modèles

```powershell
.\un_tp1.ps1
```

Les résultats des différentes configurations peuvent être comparés dans MLflow.

### 7.5 Promouvoir un modèle

Après avoir identifié le run souhaité, mettre à jour `RUN_ID` dans `registre.py`, puis exécuter :

```powershell
python registre.py
```

### 7.6 Faire une prédiction

Une fois l'alias `production` disponible :

```powershell
python etape6.py
```

## 8. Résultat attendu de l'inférence

`etape6.py` soumet au modèle une transaction avec les valeurs suivantes :

```text
montant     = 8500.0
anciennete  = 3
freq_24h    = 9
nuit        = 1
```

Avec les données et le modèle actuellement présents dans le projet, la prédiction attendue
pour cet exemple est généralement `[1]`, c'est-à-dire une transaction classée comme suspecte.
Le résultat exact dépend toutefois de la version du modèle enregistrée sous l'alias `production`.

## 9. Points importants et limites actuelles

1. Les données sont synthétiques et ne représentent pas un système bancaire réel.
2. Les chemins sont relatifs au dossier courant ; les scripts doivent donc être lancés depuis la racine du projet.
3. Le serveur MLflow doit être démarré avant les scripts qui utilisent le tracking URI HTTP.
4. `src/train.py` et `pipeline.py` utilisent deux expériences et deux flux différents :
   - TP1 : expérience `tp1-decouverte`, modèle `fraude-tp1` ;
   - TP2 : expérience `tp2-pipeline`, modèle `fraude-tp2`.
5. `etape6.py` et `registre.py` ciblent `fraude-tp1`, tandis que `pipeline.py` enregistre `fraude-tp2`. Il faut donc choisir le flux correspondant avant une utilisation en production.
6. `registre.py` dépend d'un `RUN_ID` précis codé en dur.
7. Les fichiers générés (`data/prepare`, `models`, `reports` et `mlartifacts`) dépendent de l'exécution et doivent être régénérés si les paramètres ou les données changent.
8. Le modèle et les données ne sont pas accompagnés d'une validation de schéma explicite.
9. Le seuil F1 est le seul critère de décision ; en production, il serait utile d'ajouter des contrôles sur la dérive des données, le coût des faux négatifs et la stabilité du modèle.
10. Les résultats numériques présents dans `reports/metrics.json` correspondent à l'état actuel
    des fichiers générés. Ils peuvent différer des résultats d'une fiche de TP ou d'une autre
    exécution si les données, les paramètres ou la version des dépendances changent.

## 10. Résumé du cycle de vie

```text
Données synthétiques
        |
        v
Préparation train/test
        |
        v
Random Forest
        |
        v
Métriques + matrice de confusion
        |
        v
Validation du seuil F1
        |
   +----+----+
   |         |
 Refus   Acceptation
             |
             v
      Enregistrement MLflow
             |
             v
       Alias production
             |
             v
          Prédiction
```

En résumé, ce projet illustre une chaîne MLOps minimale mais complète : il part de données reproductibles, entraîne et évalue un modèle, trace les expériences, applique une règle d'acceptation et rend le modèle sélectionné disponible pour l'inférence.
