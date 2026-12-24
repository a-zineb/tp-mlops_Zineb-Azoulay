from django.db import models


class Verification(models.Model):                       # une ligne de la base par verification
    date = models.DateTimeField(auto_now_add=True)
    montant = models.FloatField()
    anciennete = models.IntegerField()
    freq_24h = models.IntegerField()
    nuit = models.BooleanField()
    probabilite = models.FloatField()
    fraude = models.BooleanField()
    id_requete = models.CharField(max_length=16)        # le meme identifiant que dans le journal de l'API
