"""Controles automatiques du TP 11 (fichier ecrit par lancer-tp11.ps1).
Envoie les formulaires des sites Flask et Django comme un navigateur, puis affiche
le message de la page sous la forme  NOM => message. Chaque page recue est gardee
dans captures/ (HTML), pour en faire une capture d'ecran.
Usage :
    python outils/controle.py flask  PREFIXE     (site Flask, port 5000)
    python outils/controle.py django PREFIXE     (site Django, port 8090, 4 dossiers)
    python outils/controle.py benali PREFIXE     (site Django, dossier Benali seul)
    python outils/controle.py moins5 PREFIXE     (site Django, montant -5 seul)
"""
import html
import re
import sys
import unicodedata
from pathlib import Path

import requests

CAPTURES = Path(__file__).resolve().parent.parent / "captures"
BENALI = {"montant": "1800", "anciennete": "30", "freq_24h": "4", "nuit": "1"}
MOINS5 = {**BENALI, "montant": "-5"}
CAS_FLASK = [("Benali", BENALI), ("montant -5", MOINS5),
             ("montant abc", {**BENALI, "montant": "abc"})]
CAS_DJANGO = [("Benali", BENALI), ("montant -5", MOINS5),
              ("250, 84, 1, jour", {"montant": "250", "anciennete": "84", "freq_24h": "1", "nuit": "0"}),
              ("12000, 2, 15, nuit", {"montant": "12000", "anciennete": "2", "freq_24h": "15", "nuit": "1"})]


def message(page):
    """Texte des blocs resultat / erreur de la page (classes ok, alerte, errorlist)."""
    blocs = re.findall(r'<(div|ul) class="(?:ok|alerte|errorlist)[^"]*"[^>]*>(.*?)</\1>', page, re.S)
    textes = [" ".join(html.unescape(re.sub(r"<[^>]+>", " ", b)).split()) for _, b in blocs]
    texte = " / ".join(t for t in textes if t) or "(aucun message)"
    return unicodedata.normalize("NFKD", texte).encode("ascii", "ignore").decode()


def garder(prefixe, nom, page):
    CAPTURES.mkdir(exist_ok=True)
    nom_fichier = re.sub(r"[^a-z0-9]+", "_", nom.lower()).strip("_")
    (CAPTURES / f"{prefixe}_{nom_fichier}.html").write_text(page, encoding="utf-8")


def flask(prefixe):
    for nom, donnees in CAS_FLASK:
        r = requests.post("http://localhost:5000/", data=donnees, timeout=15)
        garder(prefixe, nom, r.text)
        print(f"{nom} => {message(r.text)}")


def django(prefixe, cas):
    url = "http://localhost:8090/"
    s = requests.Session()
    for nom, donnees in cas:
        s.get(url, timeout=15)                          # la page pose le cookie csrftoken
        champs = {k: v for k, v in donnees.items() if k != "nuit"}
        if donnees["nuit"] == "1":
            champs["nuit"] = "on"                       # case "Operation de nuit" cochee
        champs["csrfmiddlewaretoken"] = s.cookies.get("csrftoken")
        r = s.post(url, data=champs, headers={"Referer": url}, timeout=15)
        garder(prefixe, nom, r.text)
        print(f"{nom} => {message(r.text)}")


if __name__ == "__main__":
    action, prefixe = sys.argv[1], sys.argv[2]
    if action == "flask":
        flask(prefixe)
    elif action == "django":
        django(prefixe, CAS_DJANGO)
    elif action == "benali":
        django(prefixe, CAS_DJANGO[:1])
    elif action == "moins5":
        django(prefixe, CAS_DJANGO[1:2])
