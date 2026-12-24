import requests
from django.conf import settings
from django.shortcuts import render

from .forms import TransactionForm
from .models import Verification


def verifier(request):
    form = TransactionForm(request.POST or None)
    resultat = erreur = None
    if form.is_valid():                                 # champs presents et dans les bornes
        donnees = dict(form.cleaned_data, nuit=int(form.cleaned_data["nuit"]))
        try:
            r = requests.post(settings.API_URL, json=donnees, timeout=5,
                              headers={"X-API-Key": settings.API_KEY})
            r.raise_for_status()                        # 401, 422, 500... -> exception
            resultat = r.json()
            Verification.objects.create(**donnees, probabilite=resultat["probabilite"],
                                        fraude=resultat["fraude"],
                                        id_requete=resultat["id_requete"])
        except requests.RequestException:
            erreur = "Service de prediction indisponible, reessayez plus tard."
    return render(request, "fraude/verifier.html",
                  {"form": form, "resultat": resultat, "erreur": erreur})
