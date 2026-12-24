from pathlib import Path
import numpy as np
import pandas as pd


def load_raw(path):
    """Lit le fichier brut (XLSX ou CSV ; cp1252) sans le modifier."""
    path = Path(path)
    if path.suffix.lower() in (".xlsx", ".xls"):
        return pd.read_excel(path, dtype=str, engine="openpyxl")
    return pd.read_csv(path, sep=";", encoding="cp1252", dtype=str)


def _num(s):
    s = s.astype(str).str.replace(r"\s", "", regex=True).str.replace(",", ".", regex=False)
    return pd.to_numeric(s, errors="coerce")


def build_features(raw):
    """Fonction unique de preparation : tableau brut -> (X numerique, y)."""
    df = raw.copy()
    for c in df.columns:
        df[c] = df[c].str.strip()

    y = df["PRINCEPS_GENERIQUE"].map({"G": 1, "P": 0}).astype(int)

    ppv, ph, br = _num(df["PPV"]), _num(df["PH"]), _num(df["PRIX_BR"])
    # prix nuls ou '-' -> manquants (evite les divisions par zero)
    ppv, ph, br = [s.where(s > 0) for s in (ppv, ph, br)]
    dosage = _num(df["DOSAGE1"])
    dci = df["DCI1"].str.upper()

    X = pd.DataFrame(index=df.index)
    X["ppv"] = ppv
    X["ph"] = ph
    X["prix_br"] = br
    X["dosage"] = dosage
    X["dosage_manquant"] = dosage.isna().astype(float)
    X["taux"] = _num(df["TAUX_REMBOURSEMENT"].str.replace("%", "", regex=False))
    # variables construites
    X["marge"] = (ppv - ph) / ppv
    X["ratio_br_ppv"] = br / ppv
    X["log_ppv"] = np.log1p(ppv)
    X["nb_presentations_dci"] = df.groupby(dci)["CODE"].transform("count").astype(float)
    X["nb_formes_dci"] = df.groupby(dci)["FORME"].transform("nunique").astype(float)
    X["nb_dosages_dci"] = df.groupby(dci)["DOSAGE1"].transform("nunique").astype(float)
    X["ppv_relatif_dci"] = ppv / ppv.groupby(dci).transform("median")
    X["rang_prix_dci"] = ppv.groupby(dci).rank(pct=True)
    return X.astype(float), y
