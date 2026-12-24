from pathlib import Path
import sys
import hashlib
import yaml

sys.path.insert(0, str(Path(__file__).resolve().parent))
from features import load_raw, _num

ROOT = Path(__file__).resolve().parents[1]
with open(ROOT / "params.yaml", encoding="utf-8-sig") as f:
    params = yaml.safe_load(f)

raw_path = ROOT / params["data"]["raw"]
print("--- Fichier brut ---")
print(f"Fichier : {raw_path.name}")
print(f"Taille  : {raw_path.stat().st_size} octets")
print(f"MD5     : {hashlib.md5(raw_path.read_bytes()).hexdigest()}")

df = load_raw(raw_path)
print("\n--- Dimensions ---")
print(f"{df.shape[0]} lignes, {df.shape[1]} colonnes")
print("\n--- Colonnes ---")
print(", ".join(df.columns))
print("\n--- Valeurs manquantes par colonne ---")
print(df.isna().sum().to_string())
print("\n--- Repartition de la cible (P = princeps, G = generique) ---")
print(df["PRINCEPS_GENERIQUE"].value_counts().to_string())
print("\n--- Repartition des taux de remboursement ---")
print(df["TAUX_REMBOURSEMENT"].value_counts().to_string())
ppv = _num(df["PPV"])
print("\n--- Statistiques du prix public (PPV, DH ; '-' compte pour 0) ---")
print(ppv.fillna(0).describe().round(2).to_string())
print(f"Prix absents ('-') : {ppv.isna().sum()}")
print("\n--- Molecules ---")
print(f"{df['DCI1'].nunique()} molecules (DCI) differentes")
