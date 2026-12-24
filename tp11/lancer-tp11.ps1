<#
  lancer-tp11.ps1 - TP 11 : applications web (Flask, Django) et mobile (React Native)
  ---------------------------------------------------------------------------------
  Ou    : tp-mlops\tp11\lancer-tp11.ps1  (le dossier tp11 = le "tp11-projet" du sujet)
  Comment : ouvrir dans PowerShell ISE puis F5.
            Si les scripts sont bloques, taper d'abord dans la console ISE :
              Set-ExecutionPolicy -Scope Process -ExecutionPolicy RemoteSigned
            (Scope Process = seulement cette fenetre, rien n'est change sur le systeme.)
  Arret   : dans la console ISE :  & '.\lancer-tp11.ps1' -Nettoyer
            (arrete les serveurs lances par ce script et les conteneurs du TP)

  Ce que fait le script, dans l'ordre du sujet :
    0. verifie les logiciels (Python/.venv, Node 22+, Git, Docker) et propose de les
       installer avec winget s'ils manquent ; installe Flask et Django dans .venv
    1-3.  Partie A : copie l'API du TP 10, main.py avec CORS lu dans .env, verifications
    4-9.  Partie B : site Flask v1 puis v2, site Django (base, admin, historique)
    10-14 Partie C : application React Native (Expo), couche service testee sans ecran
    15-18 Partie D : API en conteneur, trace de bout en bout, plan de tests, livraison
  Chaque resultat est compare au "RESULTAT ATTENDU" du sujet : [OK] ou [ECHEC].
  Le fichier bilan-tp11.md est rempli avec les valeurs reellement obtenues.

  Parcours mobile : React Native (Node.js est deja installe ; Flutter demanderait
  un SDK de plusieurs Go). Le script est en ASCII pur (sans accents) volontairement :
  PowerShell 5.1 lit mal l'UTF-8 sans BOM.
#>
param([switch]$Nettoyer)

$ErrorActionPreference = 'Stop'

# =============================================================================
# 0. Chemins et reglages
# =============================================================================
$Projet = $PSScriptRoot
if (-not $Projet -and $psISE) { $Projet = Split-Path -Parent $psISE.CurrentFile.FullPath }
if (-not $Projet) { throw 'Enregistrez ce script dans tp-mlops\tp11 puis lancez-le avec F5.' }

$Racine   = Split-Path -Parent $Projet          # tp-mlops
$Tp10     = Join-Path $Racine 'tp10-api'
$ApiDir   = Join-Path $Projet 'api'
$Django   = Join-Path $Projet 'web_django'
$Mobile   = Join-Path $Projet 'app_mobile'
$Logs     = Join-Path $Projet 'logs'
$Captures = Join-Path $Projet 'captures'
$PidFile  = Join-Path $Logs 'pids.txt'
$Venv     = Join-Path $Racine '.venv'
$Py       = Join-Path $Venv 'Scripts\python.exe'
$Cle      = 'cle-app-mobile-tp11'                # cle de demonstration du sujet (pas un secret)

New-Item -ItemType Directory -Force -Path $Logs, $Captures | Out-Null
$env:PYTHONUNBUFFERED  = '1'    # les print() de Python arrivent tout de suite dans les journaux
$env:EXPO_NO_TELEMETRY = '1'    # (variables de CETTE session seulement)

$script:Serveurs  = @{}
$script:Journaux  = @{}
$script:Resultats = New-Object System.Collections.Generic.List[object]
$R = @{}                        # valeurs obtenues, reutilisees dans le bilan

# =============================================================================
# Fonctions utilitaires
# =============================================================================
function Write-Etape([string]$Titre) {
    Write-Host ''
    Write-Host ('=' * 74) -ForegroundColor Cyan
    Write-Host "  $Titre" -ForegroundColor Cyan
    Write-Host ('=' * 74) -ForegroundColor Cyan
}

# Lance un programme (python, npx, docker...), affiche sa sortie en gris et la renvoie.
# Pourquoi : dans PowerShell 5.1 / ISE, un programme qui ecrit sur stderr (docker, pip,
# uvicorn...) est transforme en "erreur" rouge. Ici on le transforme en texte normal
# et on juge le succes avec le code de sortie ($script:Code).
function Invoke-Exe {
    param([string]$Exe, [string[]]$Arguments = @(), [string]$Dossier = $Projet, [switch]$Silencieux)
    $ancien = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    Push-Location -LiteralPath $Dossier
    try {
        & $Exe @Arguments 2>&1 | ForEach-Object {
            # une ligne de stderr arrive comme ErrorRecord : on garde son texte ; vide -> ignoree
            $l = if ($_ -is [System.Management.Automation.ErrorRecord]) { $_.Exception.Message } else { "$_" }
            if ($l -eq 'System.Management.Automation.RemoteException') { $l = '' }
            if (-not $Silencieux) { Write-Host "    $l" -ForegroundColor DarkGray }
            $l
        }
        $script:Code = $LASTEXITCODE
    } finally {
        Pop-Location
        $ErrorActionPreference = $ancien
    }
}

function Assert-Code([string]$Quoi) {
    if ($script:Code -ne 0) { throw "$Quoi a echoue (code $script:Code). Lisez la sortie ci-dessus." }
}

# Ecrit un fichier en ASCII, comme les blocs  @' ... '@ | Set-Content -Encoding ascii  du sujet
function Write-Fichier([string]$Base, [string]$Relatif, [string]$Contenu) {
    $chemin = Join-Path $Base $Relatif
    New-Item -ItemType Directory -Force -Path (Split-Path -Parent $chemin) | Out-Null
    Set-Content -LiteralPath $chemin -Value $Contenu -Encoding ascii
    Write-Host "  ecrit : $chemin" -ForegroundColor DarkGray
}

# Compare un resultat obtenu au resultat attendu (expression reguliere)
function Test-Resultat([string]$Etape, [string]$Nom, [string]$Obtenu, [string]$Motif) {
    $ok = [bool]($Obtenu -match $Motif)
    $script:Resultats.Add([pscustomobject]@{ Etape = $Etape; Test = $Nom; OK = $ok; Obtenu = $Obtenu })
    if ($ok) { Write-Host "  [OK]    $Nom" -ForegroundColor Green }
    else     { Write-Host "  [ECHEC] $Nom  ->  obtenu : $Obtenu" -ForegroundColor Red }
}

function Find-Ligne($Lignes, [string]$Motif) {
    $l = @($Lignes) | Where-Object { $_ -match $Motif } | Select-Object -First 1
    if ($l) { return "$l".Trim() } else { return '(rien)' }
}

# Lignes "NOM => message" produites par outils/controle.py -> table NOM -> message
function ConvertFrom-Controle($Lignes) {
    $t = [ordered]@{}
    foreach ($l in @($Lignes)) { if ($l -match '^(.+?) => (.*)$') { $t[$Matches[1].Trim()] = $Matches[2].Trim() } }
    return $t
}

# Lignes "1. dossier Benali -> ..." produites par essai.mjs -> table numero -> message
function ConvertFrom-Essai($Lignes) {
    $t = @{}
    foreach ($l in @($Lignes)) { if ($l -match '^(\d)\.\s.*?->\s*(.*)$') { $t[$Matches[1]] = $Matches[2].Trim() } }
    return $t
}

# Lit un journal meme s'il est encore ouvert en ecriture par le serveur
function Read-Journal([string]$Fichier) {
    try {
        $fs = [IO.File]::Open($Fichier, 'Open', 'Read', 'ReadWrite, Delete')
        $sr = New-Object IO.StreamReader($fs)
        $t = $sr.ReadToEnd(); $sr.Close(); return $t
    } catch { return '' }
}

function Wait-Url([string]$Url, [int]$Secondes = 60) {
    $fin = (Get-Date).AddSeconds($Secondes)
    while ((Get-Date) -lt $fin) {
        try {
            $null = Invoke-WebRequest -Uri $Url -UseBasicParsing -TimeoutSec 3
            return $true
        } catch {
            if ($_.Exception.Response) { return $true }   # repond (meme 4xx) = serveur pret
        }
        Start-Sleep -Milliseconds 800
    }
    return $false
}

function Wait-Port([int]$Port, [int]$Secondes = 30) {
    $fin = (Get-Date).AddSeconds($Secondes)
    while ((Get-Date) -lt $fin) {
        $c = New-Object Net.Sockets.TcpClient
        try { $c.Connect('127.0.0.1', $Port); return $true } catch { Start-Sleep -Milliseconds 500 } finally { $c.Close() }
    }
    return $false
}

# --- Serveurs en arriere-plan ------------------------------------------------
# Chaque serveur (API, Flask, Django, Expo, serveur muet) tourne cache ; sa sortie va
# dans logs\<nom>.*.log et une petite fenetre "journal" l'affiche en direct.
# Les PID sont notes dans logs\pids.txt (avec l'heure de demarrage, pour ne jamais
# arreter un autre programme qui aurait recupere le meme numero).
function Save-Pid($Process, [string]$Nom) {
    Add-Content -LiteralPath $PidFile -Value ('{0};{1};{2}' -f $Process.Id, $Process.StartTime.Ticks, $Nom) -Encoding ascii
}

function Format-Args([string[]]$A) {
    ($A | ForEach-Object { if ($_ -match '[\s"]') { '"' + ($_ -replace '"', '\"') + '"' } else { $_ } }) -join ' '
}

function Start-Serveur {
    param([string]$Nom, [string]$Exe, [string[]]$Arguments, [string]$Dossier, [string]$Suivre = 'err')
    $out = Join-Path $Logs "$Nom.out.log"
    $err = Join-Path $Logs "$Nom.err.log"
    $p = Start-Process -FilePath $Exe -ArgumentList (Format-Args $Arguments) -WorkingDirectory $Dossier `
        -RedirectStandardOutput $out -RedirectStandardError $err -WindowStyle Hidden -PassThru
    Save-Pid $p $Nom
    $script:Serveurs[$Nom] = $p
    $journal = if ($Suivre -eq 'err') { $err } else { $out }
    $cmd = "`$host.UI.RawUI.WindowTitle = 'TP11 - $Nom'; Get-Content -LiteralPath '$journal' -Wait"
    $f = Start-Process powershell.exe -ArgumentList "-NoExit -NoProfile -Command `"$cmd`"" -PassThru
    Save-Pid $f "$Nom-journal"
    $script:Journaux[$Nom] = $f
    Write-Host "  demarre : $Nom (PID $($p.Id)), journal : $journal" -ForegroundColor DarkGray
}

function Stop-Arbre([int]$Id) { Invoke-Exe 'taskkill.exe' @('/PID', "$Id", '/T', '/F') -Silencieux | Out-Null }

function Stop-Serveur([string]$Nom) {
    foreach ($table in $script:Serveurs, $script:Journaux) {
        $p = $table[$Nom]
        if ($p -and -not $p.HasExited) { Stop-Arbre $p.Id }
        $table.Remove($Nom)
    }
    Start-Sleep -Seconds 1
    Write-Host "  arrete : $Nom" -ForegroundColor DarkGray
}

# Arrete tout ce que CE script a lance (lors d'un essai precedent ou avec -Nettoyer)
function Stop-Tout {
    if (Test-Path -LiteralPath $PidFile) {
        foreach ($l in Get-Content -LiteralPath $PidFile) {
            $id, $debut, $nom = $l -split ';'
            if ($id -notmatch '^\d+$') { continue }
            $p = Get-Process -Id ([int]$id) -ErrorAction SilentlyContinue
            if ($p -and "$($p.StartTime.Ticks)" -eq $debut) { Stop-Arbre $p.Id; Write-Host "  arrete : $nom" -ForegroundColor DarkGray }
        }
        Set-Content -LiteralPath $PidFile -Value '' -Encoding ascii
    }
    if (Get-Command docker -ErrorAction SilentlyContinue) {
        Invoke-Exe 'docker' @('rm', '-f', 'fraude-tp11', 'sans-cors') -Silencieux | Out-Null
    }
}

# --- Capture d'ecran avec Chrome sans fenetre (facultatif) -----------------------
$Chrome = @("$env:ProgramFiles\Google\Chrome\Application\chrome.exe",
            "${env:ProgramFiles(x86)}\Google\Chrome\Application\chrome.exe",
            "$env:LOCALAPPDATA\Google\Chrome\Application\chrome.exe") |
          Where-Object { Test-Path -LiteralPath $_ } | Select-Object -First 1

function Save-Capture([string]$Source, [string]$Png, [string]$Taille = '640,620', [int]$BudgetMs = 1500) {
    if (-not $Chrome) { return 'a faire (Chrome absent)' }
    if (Test-Path -LiteralPath $Source) { $Source = ([Uri](Resolve-Path -LiteralPath $Source).Path).AbsoluteUri }
    $profil = Join-Path $env:TEMP 'tp11-chrome-capture'      # profil separe : ne touche pas a votre Chrome
    $a = Format-Args @('--headless=new', '--disable-gpu', '--hide-scrollbars', '--no-first-run',
                       "--user-data-dir=$profil", "--window-size=$Taille", "--virtual-time-budget=$BudgetMs",
                       "--screenshot=$Png", $Source)
    $p = Start-Process -FilePath $Chrome -ArgumentList $a -WindowStyle Hidden -PassThru
    if (-not $p.WaitForExit(60000)) { Stop-Arbre $p.Id }
    if (Test-Path -LiteralPath $Png) { return 'captures/' + (Split-Path -Leaf $Png) } else { return 'a faire' }
}

# --- Installation des logiciels ----------------------------------------------------
function Update-CheminSession {
    # relit le PATH du systeme dans CETTE session (apres une installation winget) ; ne modifie rien
    $env:Path = [Environment]::GetEnvironmentVariable('Path', 'Machine') + ';' + [Environment]::GetEnvironmentVariable('Path', 'User')
}

function Install-Winget([string]$Nom, [string]$Id, [string]$Note) {
    Write-Host "  $Nom est absent ou trop ancien." -ForegroundColor Yellow
    if ($Note) { Write-Host "  Note : $Note" -ForegroundColor Yellow }
    if (-not (Get-Command winget -ErrorAction SilentlyContinue)) {
        throw "winget introuvable : installez $Nom a la main, puis relancez le script."
    }
    $rep = Read-Host "  Installer $Nom maintenant avec winget ($Id) ? (o/n)"
    if ($rep -notmatch '^[oOyY]') { throw "$Nom est necessaire pour ce TP : arret." }
    Invoke-Exe 'winget' @('install', '--id', $Id, '-e', '--accept-source-agreements', '--accept-package-agreements') | Out-Null
    Update-CheminSession
}

function Get-IpPoste {
    $ips = Get-NetIPAddress -AddressFamily IPv4 -ErrorAction SilentlyContinue |
        Where-Object { $_.IPAddress -notmatch '^(127\.|169\.254\.)' -and $_.InterfaceAlias -notmatch 'vEthernet|WSL|Docker|Loopback' }
    $wifi = $ips | Where-Object { $_.InterfaceAlias -match 'Wi-?Fi|WLAN' } | Select-Object -First 1
    if ($wifi) { return $wifi.IPAddress }
    return ($ips | Select-Object -First 1).IPAddress
}

# =============================================================================
# Mode -Nettoyer : tout arreter puis sortir
# =============================================================================
if ($Nettoyer) {
    Write-Etape 'NETTOYAGE : arret des serveurs et conteneurs du TP 11'
    Stop-Tout
    Write-Host '  Termine.' -ForegroundColor Green
    return
}

# =============================================================================
# PREREQUIS : logiciels, Docker demarre, paquets Python, ports libres
# =============================================================================
Write-Etape 'PREREQUIS - verification (et installation si besoin) des logiciels'
Stop-Tout    # arrete ce qu'un essai precedent du script aurait laisse tourner

if (-not (Test-Path -LiteralPath (Join-Path $Tp10 'models\model.pkl'))) {
    throw "Introuvable : $Tp10\models\model.pkl. Le TP 10 doit etre fait avant le TP 11."
}

# Git
if (-not (Get-Command git -ErrorAction SilentlyContinue)) { Install-Winget 'Git' 'Git.Git' 'demande les droits administrateur (fenetre UAC).' }
Write-Host "  Git     : $((& git --version) -join ' ')" -ForegroundColor Green

# Node.js 22+ (parcours React Native)
$nodeOk = $false
if (Get-Command node -ErrorAction SilentlyContinue) {
    $vNode = ((& node -v) -join '').Trim().TrimStart('v')
    $nodeOk = ([version]$vNode -ge [version]'22.0.0')
}
if (-not $nodeOk) { Install-Winget 'Node.js LTS (22 ou plus)' 'OpenJS.NodeJS.LTS' 'demande les droits administrateur (fenetre UAC).' }
Write-Host "  Node.js : $((& node -v) -join '')" -ForegroundColor Green
$Npm = (Get-Command npm.cmd).Source
$Npx = (Get-Command npx.cmd).Source

# Docker Desktop
if (-not (Get-Command docker -ErrorAction SilentlyContinue)) {
    Install-Winget 'Docker Desktop' 'Docker.DockerDesktop' 'droits administrateur + WSL 2 ; un redemarrage de Windows peut etre demande.'
    if (-not (Get-Command docker -ErrorAction SilentlyContinue)) {
        throw 'Docker vient d etre installe : redemarrez Windows, lancez Docker Desktop une fois, puis relancez ce script.'
    }
}
Invoke-Exe 'docker' @('info') -Silencieux | Out-Null
if ($script:Code -ne 0) {
    $dd = Join-Path $env:ProgramFiles 'Docker\Docker\Docker Desktop.exe'
    if (Test-Path -LiteralPath $dd) {
        Write-Host '  Docker Desktop est arrete : demarrage (jusqu a 3 minutes)...' -ForegroundColor Yellow
        Start-Process -FilePath $dd
        $fin = (Get-Date).AddMinutes(3)
        do { Start-Sleep -Seconds 5; Invoke-Exe 'docker' @('info') -Silencieux | Out-Null } while ($script:Code -ne 0 -and (Get-Date) -lt $fin)
    }
    if ($script:Code -ne 0) { throw 'Docker ne repond pas : demarrez Docker Desktop a la main puis relancez.' }
}
Write-Host "  Docker  : $((& docker --version) -join '')" -ForegroundColor Green

# Python 3.12 + environnement .venv de tp-mlops
if (-not (Test-Path -LiteralPath $Py)) {
    $pySys = Get-Command python -ErrorAction SilentlyContinue
    if (-not $pySys -or $pySys.Source -match 'WindowsApps') {
        Install-Winget 'Python 3.12' 'Python.Python.3.12' 'installation pour votre utilisateur seulement.'
    }
    Write-Host "  creation de $Venv" -ForegroundColor Yellow
    Invoke-Exe 'python' @('-m', 'venv', $Venv) | Out-Null; Assert-Code 'python -m venv'
    Invoke-Exe $Py @('-m', 'pip', 'install', '-r', (Join-Path $Tp10 'requirements.txt')) | Out-Null; Assert-Code 'pip install'
}
Write-Host "  Python  : $((& $Py --version) -join '') ($Py)" -ForegroundColor Green

# Paquets Python : ceux de l'API (TP 10) + Flask et Django (partie B), dans .venv seulement
$paquets = [ordered]@{ fastapi = 'fastapi'; uvicorn = 'uvicorn'; pandas = 'pandas'; joblib = 'joblib'
                       sklearn = 'scikit-learn'; dotenv = 'python-dotenv'; requests = 'requests'
                       flask = 'flask'; django = 'django' }
$manque = @()
foreach ($m in $paquets.Keys) {
    Invoke-Exe $Py @('-c', "import $m") -Silencieux | Out-Null
    if ($script:Code -ne 0) { $manque += $paquets[$m] }
}
if ($manque) {
    Write-Host "  pip install $($manque -join ' ')  (dans .venv)" -ForegroundColor Yellow
    Invoke-Exe $Py (@('-m', 'pip', 'install') + $manque) | Out-Null; Assert-Code 'pip install'
}
# (pas de guillemets doubles dans -c : PowerShell 5.1 les abime en les passant a python)
$vers = Invoke-Exe $Py @('-c', 'import django, fastapi; from importlib.metadata import version as v; print(''flask'', v(''flask''), ''/ django'', django.get_version(), ''/ fastapi'', fastapi.__version__)') -Silencieux
Write-Host "  Paquets : $vers" -ForegroundColor Green
if ($Chrome) { Write-Host "  Chrome  : present (captures d'ecran automatiques)" -ForegroundColor Green }
else         { Write-Host '  Chrome  : absent -> captures a faire a la main (facultatif)' -ForegroundColor Yellow }

# Ports utilises par le TP : ils doivent etre libres
$ports = @{ 8000 = 'API'; 5000 = 'Flask'; 8090 = 'Django'; 8083 = 'Expo web'; 8998 = 'serveur muet' }
foreach ($port in $ports.Keys) {
    $c = Get-NetTCPConnection -LocalPort $port -State Listen -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($c) {
        $qui = (Get-Process -Id $c.OwningProcess -ErrorAction SilentlyContinue).ProcessName
        Write-Host "  Port $port ($($ports[$port])) deja pris par '$qui' (PID $($c.OwningProcess))." -ForegroundColor Red
        if ($port -eq 8000) { Write-Host '  Un conteneur du TP 10 ? Voir : docker ps   puis   docker stop <nom>' -ForegroundColor Yellow }
        throw "Liberez le port $port puis relancez le script."
    }
}
Write-Host '  Ports 8000, 5000, 8090, 8083, 8998 : libres' -ForegroundColor Green

# Mot de passe du compte d'administration Django (demande maintenant pour que la suite tourne seule)
# On redemande tant que le mot de passe est vide ou trop court (Django refuse un compte sans mot de passe)
do {
    $mdp = Read-Host "  Choisissez un mot de passe pour le compte admin Django 'prof' (8 caracteres ou plus)" -AsSecureString
    $MdpAdmin = [Runtime.InteropServices.Marshal]::PtrToStringAuto([Runtime.InteropServices.Marshal]::SecureStringToBSTR($mdp))
    if ($MdpAdmin.Length -lt 8) { Write-Host '  Mot de passe vide ou trop court, recommencez.' -ForegroundColor Red }
} while ($MdpAdmin.Length -lt 8)

# =============================================================================
# ETAPE 1 - Partie A : preparer le dossier du projet
# =============================================================================
Write-Etape 'ETAPE 1 - Partie A : dossier du projet (API reprise du TP 10)'
New-Item -ItemType Directory -Force -Path (Join-Path $ApiDir 'api'), (Join-Path $ApiDir 'models') | Out-Null
Copy-Item -LiteralPath (Join-Path $Tp10 'models\model.pkl') -Destination (Join-Path $ApiDir 'models') -Force
foreach ($f in 'requirements.txt', 'Dockerfile', '.dockerignore', 'appel.py') {
    Copy-Item -LiteralPath (Join-Path $Tp10 $f) -Destination $ApiDir -Force
}
# Le conteneur lancera api.main:app (la version de ce TP) au lieu de api.main_securisee:app
$dockerfile = Join-Path $ApiDir 'Dockerfile'
$d = (Get-Content -LiteralPath $dockerfile) -replace 'api\.main_securisee:app', 'api.main:app'
$d | Set-Content -LiteralPath $dockerfile -Encoding ascii
$cmdLine = Find-Ligne (Get-Content -LiteralPath $dockerfile) '^CMD'
Write-Host "  $cmdLine"
Test-Resultat 'E1' 'Dockerfile lance api.main:app' $cmdLine 'api\.main:app'

# =============================================================================
# ETAPE 2 - API avec CORS lu dans .env, puis verification
# =============================================================================
Write-Etape 'ETAPE 2 - API avec CORS lu dans .env, puis verification'
$c = @'
import logging
import os
import secrets
import time
import uuid
from collections import defaultdict, deque

import joblib
import pandas as pd
from fastapi import Depends, FastAPI, HTTPException, Security
from fastapi.middleware.cors import CORSMiddleware
from fastapi.security import APIKeyHeader
from pydantic import BaseModel, ConfigDict, Field

VERSION_MODELE = "1.0.0"
CLE_API = os.environ["API_KEY"]                         # secret lu dans l'environnement
LIMITE = int(os.getenv("LIMITE_PAR_MINUTE", "60"))      # requetes par minute et par cle
logging.basicConfig(level=logging.INFO, format="%(asctime)s %(levelname)s %(message)s")
journal = logging.getLogger("fraude-api")
modele = joblib.load("models/model.pkl")                # charge une seule fois, au demarrage
app = FastAPI(title="API de detection de fraude", version=VERSION_MODELE)
# CORS : les pages web (Expo 8083, Flutter web 8082) n'ont le droit d'appeler l'API
# que si leur adresse figure dans ORIGINES_WEB (fichier .env), separees par des virgules.
ORIGINES = [o.strip() for o in os.getenv("ORIGINES_WEB", "").split(",") if o.strip()]
app.add_middleware(CORSMiddleware, allow_origins=ORIGINES, allow_methods=["GET", "POST"],
                   allow_headers=["Content-Type", "X-API-Key"])
journal.info("origines web autorisees (CORS) : %s", ORIGINES or "AUCUNE")


class Transaction(BaseModel):                           # ce que l'API accepte
    model_config = ConfigDict(extra="forbid")           # champ inconnu = requete refusee
    montant: float = Field(gt=0, le=1_000_000, description="montant en MAD")
    anciennete: int = Field(ge=0, le=600, description="anciennete du compte, en mois")
    freq_24h: int = Field(ge=0, le=500, description="operations sur les 24 dernieres heures")
    nuit: int = Field(ge=0, le=1, description="1 si l'operation a lieu la nuit")


class Prediction(BaseModel):                            # ce que l'API renvoie
    fraude: bool
    probabilite: float
    version_modele: str
    id_requete: str


schema_cle = APIKeyHeader(name="X-API-Key", auto_error=False)   # cle dans l'en-tete X-API-Key


def verifier_cle(cle: str | None = Security(schema_cle)):
    if not cle or not secrets.compare_digest(cle, CLE_API):      # comparaison a temps constant
        raise HTTPException(status_code=401, detail="cle d'API absente ou invalide")
    return cle


appels = defaultdict(deque)                             # heures des derniers appels, par cle


def limiter_debit(cle: str = Depends(verifier_cle)):
    maintenant = time.time()
    fenetre = appels[cle]
    while fenetre and maintenant - fenetre[0] > 60:     # on oublie les appels > 1 minute
        fenetre.popleft()
    if len(fenetre) >= LIMITE:
        raise HTTPException(status_code=429,
                            detail="trop de requetes, reessayez dans une minute")
    fenetre.append(maintenant)


@app.get("/health")
def health():
    return {"statut": "ok", "modele_charge": modele is not None}


@app.get("/v1/model-info", dependencies=[Depends(limiter_debit)])
def model_info():
    return {"version_modele": VERSION_MODELE, "variables": list(modele.feature_names_in_)}


@app.post("/v1/predict", response_model=Prediction, dependencies=[Depends(limiter_debit)])
def predict(t: Transaction):
    debut = time.perf_counter()
    X = pd.DataFrame([t.model_dump()])
    p = float(modele.predict_proba(X)[0, 1])
    rid = uuid.uuid4().hex[:8]
    duree = (time.perf_counter() - debut) * 1000
    journal.info("prediction id=%s version=%s proba=%.4f duree_ms=%.1f",
                 rid, VERSION_MODELE, p, duree)       # aucune donnee personnelle
    return Prediction(fraude=p > 0.5, probabilite=round(p, 4),
                      version_modele=VERSION_MODELE, id_requete=rid)
'@
Write-Fichier $ApiDir 'api\main.py' $c

# .env avec des fins de ligne Unix (\n) : docker --env-file garderait sinon un \r dans les valeurs
[IO.File]::WriteAllText((Join-Path $ApiDir '.env'),
    "API_KEY=$Cle`nORIGINES_WEB=http://localhost:8083,http://localhost:8082`n", [Text.Encoding]::ASCII)
Write-Host "  ecrit : $ApiDir\.env (jamais commite)" -ForegroundColor DarkGray

$c = @'
"""Quelles pages web ont le droit d'appeler l'API ? (pre-verification CORS d'un navigateur)
Usage : python verifier_cors.py      (l'API doit tourner sur le port 8000)"""
import requests

for origine in ["http://localhost:8083", "http://localhost:8082", "http://localhost:9999"]:
    r = requests.options("http://localhost:8000/v1/predict", timeout=5, headers={
        "Origin": origine, "Access-Control-Request-Method": "POST",
        "Access-Control-Request-Headers": "content-type,x-api-key"})
    autorisee = r.headers.get("access-control-allow-origin") == origine
    print(f"{origine:24} -> {r.status_code}  {'autorisee' if autorisee else 'REFUSEE'}")
'@
Write-Fichier $ApiDir 'verifier_cors.py' $c

# "Terminal 1" : uvicorn api.main:app --host 0.0.0.0 --port 8000 --env-file .env
Write-Host '  (Windows peut demander d autoriser Python dans le pare-feu : necessaire seulement pour un telephone)' -ForegroundColor Yellow
Start-Serveur 'api' $Py @('-m', 'uvicorn', 'api.main:app', '--host', '0.0.0.0', '--port', '8000', '--env-file', '.env') $ApiDir
if (-not (Wait-Url 'http://localhost:8000/health' 60)) { throw "L'API ne demarre pas : lisez $Logs\api.err.log" }

$ligneCors = Find-Ligne ((Read-Journal (Join-Path $Logs 'api.err.log')) -split "`n") 'origines web autorisees'
Test-Resultat 'E2' 'Demarrage : origines CORS 8083 et 8082 lues dans .env' $ligneCors '8083.*8082'
$health = Invoke-Exe $Py @('appel.py', 'GET', 'http://localhost:8000/health') $ApiDir
Test-Resultat 'E2' 'GET /health -> 200' ($health -join ' ') '^200 OK.*"modele_charge":true'
$pred = Invoke-Exe $Py @('appel.py', 'POST', 'http://localhost:8000/v1/predict', '--cle', $Cle) $ApiDir
$R.ApiBenali = ($pred -join ' ')
Test-Resultat 'E2' 'POST /v1/predict Mme Benali -> 0.8899' $R.ApiBenali '"probabilite":0\.8899'
$cors = Invoke-Exe $Py @('verifier_cors.py') $ApiDir
$R.Cors = $cors
Test-Resultat 'E2' 'CORS : 8083 autorisee' (Find-Ligne $cors '8083') 'autorisee'
Test-Resultat 'E2' 'CORS : 8082 autorisee' (Find-Ligne $cors '8082') 'autorisee'
Test-Resultat 'E2' 'CORS : 9999 refusee'   (Find-Ligne $cors '9999') 'REFUSEE'

# =============================================================================
# ETAPE 3 - Contrat et adresse de l'API
# =============================================================================
Write-Etape "ETAPE 3 - Contrat et adresse de l'API"
$R.Ip = Get-IpPoste
Write-Host "  Adresse IPv4 du poste : $($R.Ip)"
$hIp = Invoke-Exe $Py @('appel.py', 'GET', "http://$($R.Ip):8000/health") $ApiDir
$R.HealthIp = ($hIp -join ' ')
Test-Resultat 'E3' "API joignable par l'adresse du poste ($($R.Ip))" $R.HealthIp '^200 OK'
Write-Host '  Contrat lisible sur http://localhost:8000/docs (reporte dans bilan-tp11.md)' -ForegroundColor DarkGray

# Outil de controle : envoie les formulaires Flask/Django comme le ferait un navigateur
$c = @'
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
'@
Write-Fichier $Projet 'outils\controle.py' $c

# =============================================================================
# ETAPE 4 - Partie B : Flask, le modele dans l'application web (version 1)
# =============================================================================
Write-Etape "ETAPE 4 - Flask version 1 : le modele dans l'application web"
$c = @'
<!doctype html>
<html lang="fr"><head><meta charset="utf-8"><title>Controle de fraude</title>
<style>
 body{font-family:Calibri,Arial,sans-serif;background:#F2F5FB;color:#22304F;margin:0}
 header{background:#1B2A5B;color:#fff;padding:14px 28px;font-size:20px;font-weight:bold}
 header small{color:#7FE3CD;font-weight:normal;margin-left:10px}
 main{max-width:520px;margin:24px auto;background:#fff;border:1px solid #E2E7F2;padding:22px 28px}
 label{display:block;margin-top:12px;font-weight:bold}
 input,select{width:100%;padding:7px;font-size:16px;margin-top:4px;box-sizing:border-box}
 button{margin-top:18px;background:#00B396;color:#fff;border:0;padding:10px 22px;font-size:16px}
 .ok{background:#D6F1EA;color:#0B4F47;padding:12px;margin-top:16px}
 .alerte{background:#FDF1F0;color:#B03E38;padding:12px;margin-top:16px}
</style></head>
<body><header>Controle de fraude <small>application web Flask</small></header>
<main>
  <form method="post">
    <label>Montant (MAD)<input name="montant" value="{{ valeurs.montant or 1800 }}"></label>
    <label>Anciennete du compte (mois)
      <input name="anciennete" value="{{ valeurs.anciennete or 30 }}"></label>
    <label>Operations sur 24 h<input name="freq_24h" value="{{ valeurs.freq_24h or 4 }}"></label>
    <label>Operation de nuit
      <select name="nuit"><option value="1">oui</option><option value="0">non</option></select></label>
    <button>Verifier</button>
  </form>
  {% if erreur %}<div class="alerte">{{ erreur }}</div>{% endif %}
  {% if resultat %}
  <div class="{{ 'alerte' if resultat.fraude else 'ok' }}">
    {{ 'Fraude probable' if resultat.fraude else 'Transaction normale' }} :
    probabilite {{ resultat.probabilite }}</div>
  {% endif %}
</main></body></html>
'@
Write-Fichier $Projet 'web_flask\templates\verifier.html' $c

$c = @'
import joblib
import pandas as pd
from flask import Flask, render_template, request

app = Flask(__name__)
modele = joblib.load("api/models/model.pkl")          # le modele vit DANS l'application web
CHAMPS = ["montant", "anciennete", "freq_24h", "nuit"]


@app.route("/", methods=["GET", "POST"])
def verifier():
    resultat = erreur = None
    if request.method == "POST":                      # le formulaire vient d'etre envoye
        try:
            donnees = {c: float(request.form[c]) for c in CHAMPS}
        except ValueError:                            # seule verification : est-ce un nombre ?
            erreur = "Tous les champs doivent etre des nombres."
        else:
            p = float(modele.predict_proba(pd.DataFrame([donnees]))[0, 1])
            resultat = {"fraude": p > 0.5, "probabilite": round(p, 4)}
    return render_template("verifier.html", resultat=resultat, erreur=erreur, valeurs=request.form)
'@
Write-Fichier $Projet 'web_flask\app.py' $c

# "Terminal 3" : flask --app web_flask/app run --port 5000
Start-Serveur 'flask_v1' $Py @('-m', 'flask', '--app', 'web_flask/app', 'run', '--port', '5000') $Projet
if (-not (Wait-Url 'http://localhost:5000/' 60)) { throw "Flask ne demarre pas : lisez $Logs\flask_v1.err.log" }
$R.FlaskV1 = ConvertFrom-Controle (Invoke-Exe $Py @('outils\controle.py', 'flask', 'flask_v1'))
Test-Resultat 'E4' 'Flask v1, Benali -> Fraude probable 0.8899' $R.FlaskV1['Benali'] 'Fraude probable : probabilite 0\.8899'
Test-Resultat 'E4' 'Flask v1, montant -5 -> verdict absurde (Transaction normale)' $R.FlaskV1['montant -5'] 'Transaction normale'
Test-Resultat 'E4' 'Flask v1, montant abc -> doivent etre des nombres' $R.FlaskV1['montant abc'] 'doivent etre des nombres'
Stop-Serveur 'flask_v1'

# =============================================================================
# ETAPE 5 - Flask version 2 : verifier les donnees avant de predire
# =============================================================================
Write-Etape 'ETAPE 5 - Flask version 2 : bornes verifiees avant de predire'
$c = @'
import joblib
import pandas as pd
from flask import Flask, render_template, request

app = Flask(__name__)
modele = joblib.load("api/models/model.pkl")          # le modele vit DANS l'application web
CHAMPS = ["montant", "anciennete", "freq_24h", "nuit"]
BORNES = {"montant": (0.01, 1_000_000), "anciennete": (0, 600),    # memes bornes que l'API
          "freq_24h": (0, 500), "nuit": (0, 1)}


@app.route("/", methods=["GET", "POST"])
def verifier():
    resultat = erreur = None
    if request.method == "POST":                      # le formulaire vient d'etre envoye
        try:
            donnees = {c: float(request.form[c]) for c in CHAMPS}
        except ValueError:                            # est-ce un nombre ?
            erreur = "Tous les champs doivent etre des nombres."
        else:
            hors = [c for c, (mini, maxi) in BORNES.items() if not mini <= donnees[c] <= maxi]
            if hors:                                  # valeur absurde : on ne predit pas
                erreur = "Valeur hors bornes : " + ", ".join(hors)
            else:
                p = float(modele.predict_proba(pd.DataFrame([donnees]))[0, 1])
                resultat = {"fraude": p > 0.5, "probabilite": round(p, 4)}
    return render_template("verifier.html", resultat=resultat, erreur=erreur, valeurs=request.form)
'@
Write-Fichier $Projet 'web_flask\app.py' $c
Start-Serveur 'flask_v2' $Py @('-m', 'flask', '--app', 'web_flask/app', 'run', '--port', '5000') $Projet
if (-not (Wait-Url 'http://localhost:5000/' 60)) { throw "Flask ne demarre pas : lisez $Logs\flask_v2.err.log" }
$R.FlaskV2 = ConvertFrom-Controle (Invoke-Exe $Py @('outils\controle.py', 'flask', 'flask_v2'))
Test-Resultat 'E5' 'Flask v2, Benali -> 0.8899' $R.FlaskV2['Benali'] 'Fraude probable : probabilite 0\.8899'
Test-Resultat 'E5' 'Flask v2, montant -5 -> Valeur hors bornes : montant' $R.FlaskV2['montant -5'] 'hors bornes : montant'
Stop-Serveur 'flask_v2'     # le sujet : "Arretez Flask (Ctrl+C)"

$R.CapFlask = @()
foreach ($n in 'flask_v1_benali', 'flask_v1_montant_5', 'flask_v2_montant_5') {
    $R.CapFlask += Save-Capture (Join-Path $Captures "$n.html") (Join-Path $Captures "$n.png")
}

# =============================================================================
# ETAPE 6 - Django : creer le projet et l'application
# =============================================================================
Write-Etape "ETAPE 6 - Django : projet 'banque' et application 'fraude'"
New-Item -ItemType Directory -Force -Path $Django | Out-Null
if (-not (Test-Path -LiteralPath (Join-Path $Django 'manage.py'))) {
    Invoke-Exe $Py @('-m', 'django', 'startproject', 'banque', '.') $Django | Out-Null; Assert-Code 'django-admin startproject'
}
if (-not (Test-Path -LiteralPath (Join-Path $Django 'fraude'))) {
    Invoke-Exe $Py @('manage.py', 'startapp', 'fraude') $Django | Out-Null; Assert-Code 'startapp fraude'
}
$settings = Join-Path $Django 'banque\settings.py'
if (-not (Select-String -LiteralPath $settings -Pattern 'ajouts du TP 11' -SimpleMatch -Quiet)) {
$c = @'

# --- ajouts du TP 11 ---
import os                                               # noqa: E402
from dotenv import load_dotenv                          # noqa: E402

INSTALLED_APPS += ["fraude"]                            # notre application
LANGUAGE_CODE = "fr"                                    # messages en francais
TIME_ZONE = "Africa/Casablanca"
load_dotenv(BASE_DIR.parent / "api" / ".env")           # le meme fichier .env que l'API
API_URL = os.getenv("API_URL", "http://localhost:8000/v1/predict")
API_KEY = os.environ["API_KEY"]                         # jamais ecrite dans le code
'@
    Add-Content -LiteralPath $settings -Value $c -Encoding ascii
    Write-Host "  ajoute a la fin de : $settings" -ForegroundColor DarkGray
}

# =============================================================================
# ETAPE 7 - Django : modele, formulaire, vue, adresses, gabarit, administration
# =============================================================================
Write-Etape 'ETAPE 7 - Django : models, forms, views, urls, gabarit, admin'
$c = @'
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
'@
Write-Fichier $Django 'fraude\models.py' $c

$c = @'
from django import forms


class TransactionForm(forms.Form):                      # validation faite par Django
    montant = forms.FloatField(label="Montant (MAD)", min_value=0.01, max_value=1_000_000)
    anciennete = forms.IntegerField(label="Anciennete du compte (mois)", min_value=0, max_value=600)
    freq_24h = forms.IntegerField(label="Operations sur 24 h", min_value=0, max_value=500)
    nuit = forms.BooleanField(label="Operation de nuit", required=False)
'@
Write-Fichier $Django 'fraude\forms.py' $c

$c = @'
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
'@
Write-Fichier $Django 'fraude\views.py' $c

$c = @'
from django.contrib import admin
from django.urls import path

from fraude import views

urlpatterns = [
    path("", views.verifier, name="verifier"),       # la page de controle
    path("admin/", admin.site.urls),                 # l'administration
]
'@
Write-Fichier $Django 'banque\urls.py' $c

$c = @'
<!doctype html>
<html lang="fr"><head><meta charset="utf-8"><title>Controle de fraude</title>
<style>
 body{font-family:Calibri,Arial,sans-serif;background:#F2F5FB;color:#22304F;margin:0}
 header{background:#1B2A5B;color:#fff;padding:14px 28px;font-size:20px;font-weight:bold}
 header small{color:#7FE3CD;font-weight:normal;margin-left:10px}
 main{max-width:520px;margin:24px auto;background:#fff;border:1px solid #E2E7F2;padding:22px 28px}
 label{display:block;margin-top:12px;font-weight:bold}
 input[type=number]{width:100%;padding:7px;font-size:16px;box-sizing:border-box}
 button{margin-top:18px;background:#00B396;color:#fff;border:0;padding:10px 22px;font-size:16px}
 .errorlist{color:#B03E38;margin:4px 0;padding-left:18px}
 .ok{background:#D6F1EA;color:#0B4F47;padding:12px;margin-top:16px}
 .alerte{background:#FDF1F0;color:#B03E38;padding:12px;margin-top:16px}
</style></head>
<body><header>Controle de fraude <small>application web Django</small></header>
<main>
  <form method="post">
    {% csrf_token %}
    {{ form.as_p }}
    <button>Verifier</button>
  </form>
  {% if erreur %}<div class="alerte">{{ erreur }}</div>{% endif %}
  {% if resultat %}
  <div class="{% if resultat.fraude %}alerte{% else %}ok{% endif %}">
    {% if resultat.fraude %}Fraude probable{% else %}Transaction normale{% endif %} :
    probabilite {{ resultat.probabilite }} - modele {{ resultat.version_modele }},
    reference {{ resultat.id_requete }}</div>
  {% endif %}
</main></body></html>
'@
Write-Fichier $Django 'fraude\templates\fraude\verifier.html' $c

$c = @'
from django.contrib import admin

from .models import Verification


@admin.register(Verification)
class VerificationAdmin(admin.ModelAdmin):
    list_display = ["date", "montant", "anciennete", "freq_24h", "nuit",
                    "probabilite", "fraude", "id_requete"]
    list_filter = ["fraude"]
'@
Write-Fichier $Django 'fraude\admin.py' $c

# =============================================================================
# ETAPE 8 - Django : creer la base et lancer le site
# =============================================================================
Write-Etape 'ETAPE 8 - Django : check, makemigrations, migrate, superuser, runserver'
$chk = Invoke-Exe $Py @('manage.py', 'check') $Django
Test-Resultat 'E8' 'manage.py check : aucun probleme' ($chk -join ' ') 'no issues|aucun'
Invoke-Exe $Py @('manage.py', 'makemigrations', 'fraude') $Django | Out-Null; Assert-Code 'makemigrations'
Invoke-Exe $Py @('manage.py', 'migrate') $Django | Out-Null; Assert-Code 'migrate'

# createsuperuser sans questions : le mot de passe passe par une variable de CETTE session,
# effacee juste apres (il n'est jamais ecrit dans un fichier)
$env:DJANGO_SUPERUSER_PASSWORD = $MdpAdmin
Invoke-Exe $Py @('manage.py', 'createsuperuser', '--noinput', '--username', 'prof', '--email', 'prof@example.com') $Django | Out-Null
if ($script:Code -ne 0) {
    # le compte existe deja (essai precedent) : on lui donne le mot de passe saisi ci-dessus,
    # lu dans la variable d'environnement (jamais ecrit dans la commande ni dans un fichier)
    Invoke-Exe $Py @('manage.py', 'shell', '-c', 'import os; from django.contrib.auth import get_user_model as g; u = g().objects.get(username=''prof''); u.set_password(os.environ[''DJANGO_SUPERUSER_PASSWORD'']); u.save(); print(''compte prof existant : mot de passe mis a jour'')') $Django | Out-Null
}
Remove-Item Env:DJANGO_SUPERUSER_PASSWORD
$MdpAdmin = $null

# --noreload : un seul processus (sinon le rechargeur automatique en lance un second)
Start-Serveur 'django' $Py @('manage.py', 'runserver', '8090', '--noreload') $Django
if (-not (Wait-Url 'http://localhost:8090/' 60)) { throw "Django ne demarre pas : lisez $Logs\django.err.log" }

# =============================================================================
# ETAPE 9 - Django : tester et retrouver l'historique
# =============================================================================
Write-Etape "ETAPE 9 - Django : tests et historique"
$R.Django = ConvertFrom-Controle (Invoke-Exe $Py @('outils\controle.py', 'django', 'django'))
Test-Resultat 'E9' 'Django, Benali -> 0,8899 + modele + reference' $R.Django['Benali'] 'Fraude probable.*0[,.]8899.*reference [0-9a-f]{8}'
Test-Resultat 'E9' 'Django, montant -5 -> refuse par le formulaire' $R.Django['montant -5'] 'superieure ou egale'
Test-Resultat 'E9' 'Django, 250/84/1/jour -> Transaction normale' $R.Django['250, 84, 1, jour'] 'Transaction normale'
Test-Resultat 'E9' 'Django, 12000/2/15/nuit -> Fraude probable' $R.Django['12000, 2, 15, nuit'] 'Fraude probable'

# API arretee -> message clair, puis on relance l'API
Stop-Serveur 'api'
$R.DjangoPanne = (ConvertFrom-Controle (Invoke-Exe $Py @('outils\controle.py', 'benali', 'django_api_arretee')))['Benali']
Test-Resultat 'E9' 'Django, API arretee -> Service de prediction indisponible' $R.DjangoPanne 'indisponible'
Start-Serveur 'api2' $Py @('-m', 'uvicorn', 'api.main:app', '--host', '0.0.0.0', '--port', '8000', '--env-file', '.env') $ApiDir
if (-not (Wait-Url 'http://localhost:8000/health' 60)) { throw "L'API ne redemarre pas : lisez $Logs\api2.err.log" }

# Point de controle : chaque reference de l'historique est dans le journal de l'API
$journalApi = Read-Journal (Join-Path $Logs 'api.err.log')
$refs = [regex]::Matches(($R.Django.Values -join ' '), 'reference ([0-9a-f]{8})') | ForEach-Object { $_.Groups[1].Value }
foreach ($ref in $refs) { Test-Resultat 'E9' "reference $ref presente dans le journal de l'API" $journalApi "prediction id=$ref" }
$R.CapDjango = @()
foreach ($n in 'django_benali', 'django_montant_5', 'django_api_arretee_benali') {
    $R.CapDjango += Save-Capture (Join-Path $Captures "$n.html") (Join-Path $Captures "$n.png")
}
Write-Host '  Historique : http://localhost:8090/admin/ (compte prof) -> Verifications  [capture a faire a la main]' -ForegroundColor Yellow

# =============================================================================
# ETAPE 10 - Partie C : parcours React Native, creation du projet Expo
# =============================================================================
Write-Etape 'ETAPE 10 - Partie C : projet React Native (Expo) app_mobile'
if (-not (Test-Path -LiteralPath (Join-Path $Mobile 'package.json'))) {
    Write-Host '  npx create-expo-app (telecharge les modules : quelques minutes)...' -ForegroundColor Yellow
    Invoke-Exe $Npx @('--yes', 'create-expo-app@latest', 'app_mobile', '--template', 'blank') $Projet | Out-Null; Assert-Code 'create-expo-app'
}
# Si create-expo-app a cree un depot Git DANS app_mobile, git add du depot tp-mlops n'y
# verrait qu'un lien vide : on deplace ce .git dans _trash (rien n'est supprime).
$gitImbrique = Join-Path $Mobile '.git'
if (Test-Path -LiteralPath $gitImbrique) {
    $trash = Join-Path $Projet '_trash'
    New-Item -ItemType Directory -Force -Path $trash | Out-Null
    Move-Item -LiteralPath $gitImbrique -Destination (Join-Path $trash ('app_mobile.git.' + (Get-Date -Format 'yyyyMMddHHmmss')))
    Write-Host '  depot Git imbrique app_mobile\.git deplace dans _trash' -ForegroundColor Yellow
}
if (-not (Test-Path -LiteralPath (Join-Path $Mobile 'node_modules\react-native-web'))) {
    Invoke-Exe $Npx @('--yes', 'expo', 'install', 'react-dom', 'react-native-web') $Mobile | Out-Null; Assert-Code 'expo install'
}

# =============================================================================
# ETAPE 11 - Configuration et couche service
# =============================================================================
Write-Etape 'ETAPE 11 - src/config.js et src/service.js'
$c = @'
// Adresse et cle de l'API : le seul fichier qui change selon l'endroit ou tourne l'application.
//   navigateur du poste (npm run web) : http://localhost:8000
//   emulateur Android                 : http://10.0.2.2:8000
//   telephone sur le meme wifi        : http://IP_DU_POSTE:8000
export const API = { url: 'http://localhost:8000', cle: 'cle-app-mobile-tp11' };
'@
Write-Fichier $Mobile 'src\config.js' $c

$c = @'
// Couche service : toute la communication avec l'API est ici, et nulle part ailleurs.
export class ErreurService extends Error {}

const MESSAGES = {
  401: 'Application non autorisee.',
  422: 'Donnees saisies invalides.',
  429: 'Trop de demandes, patientez une minute.',
};

export async function predire(api, transaction, delaiMs = 8000) {
  const controle = new AbortController();
  const minuteur = setTimeout(() => controle.abort(), delaiMs); // delai d'attente
  let r;
  try {
    r = await fetch(`${api.url}/v1/predict`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json', 'X-API-Key': api.cle },
      body: JSON.stringify(transaction),
      signal: controle.signal,
    });
  } catch (e) {
    throw new ErreurService(e.name === 'AbortError'
      ? 'Le service ne repond pas, reessayez.' : 'Pas de connexion au service.');
  } finally {
    clearTimeout(minuteur);
  }
  if (r.ok) return r.json(); // { fraude, probabilite, version_modele, id_requete }
  throw new ErreurService(MESSAGES[r.status] ?? `Erreur du service (${r.status}).`);
}
'@
Write-Fichier $Mobile 'src\service.js' $c

# =============================================================================
# ETAPE 12 - Tester la couche service sans ecran (5 situations)
# =============================================================================
Write-Etape 'ETAPE 12 - Couche service testee sans ecran (serveur muet + essai.mjs)'
$c = @'
"""Faux serveur qui accepte les connexions mais ne repond jamais : sert a tester le delai d'attente."""
import socket

s = socket.socket()
s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
s.bind(("127.0.0.1", 8998))
s.listen()
s.settimeout(1)                                     # pour que Ctrl+C marche aussi sous Windows
print("serveur muet sur le port 8998 (Ctrl+C pour arreter)", flush=True)
connexions = []
while True:
    try:
        connexions.append(s.accept()[0])            # on garde la connexion ouverte, sans repondre
    except TimeoutError:
        pass
'@
Write-Fichier $Projet 'muet.py' $c
# "Terminal 4" : python muet.py
Start-Serveur 'muet' $Py @('muet.py') $Projet 'out'
if (-not (Wait-Port 8998 20)) { throw "Le serveur muet ne demarre pas : lisez $Logs\muet.err.log" }

$c = @'
// Essai de la couche service sans ecran : node essai.mjs
import { API } from './src/config.js';
import { predire } from './src/service.js';

const benali = { montant: 1800, anciennete: 30, freq_24h: 4, nuit: 1 };

async function essayer(cas, api, transaction, delaiMs) {
  const debut = Date.now();
  try {
    const p = await predire(api, transaction, delaiMs);
    console.log(`${cas} -> fraude=${p.fraude} probabilite=${p.probabilite} ` +
      `version=${p.version_modele} ref=${p.id_requete}`);
  } catch (e) {
    console.log(`${cas} -> message affiche : "${e.message}"`);
  }
  console.log(`      (${Date.now() - debut} ms)`);
}

await essayer('1. dossier Benali  ', API, benali);
await essayer('2. montant = -5    ', API, { ...benali, montant: -5 });
await essayer('3. mauvaise cle    ', { ...API, cle: 'cle-perdue' }, benali);
await essayer('4. API arretee     ', { ...API, url: 'http://localhost:8999' }, benali);
await essayer('5. API muette (3 s)', { ...API, url: 'http://localhost:8998' }, benali, 3000);
'@
Write-Fichier $Mobile 'essai.mjs' $c

$R.Essai = ConvertFrom-Essai (Invoke-Exe 'node' @('--no-warnings', 'essai.mjs') $Mobile)
Test-Resultat 'E12' 'Service, cas 1 Benali -> 0.8899' $R.Essai['1'] 'fraude=true probabilite=0\.8899'
Test-Resultat 'E12' 'Service, cas 2 montant -5 -> Donnees saisies invalides' $R.Essai['2'] 'Donnees saisies invalides'
Test-Resultat 'E12' 'Service, cas 3 mauvaise cle -> Application non autorisee' $R.Essai['3'] 'Application non autorisee'
Test-Resultat 'E12' 'Service, cas 4 API arretee -> Pas de connexion' $R.Essai['4'] 'Pas de connexion'
Test-Resultat 'E12' 'Service, cas 5 API muette -> Le service ne repond pas' $R.Essai['5'] 'ne repond pas'

# =============================================================================
# ETAPE 13 - L'ecran a quatre etats
# =============================================================================
Write-Etape 'ETAPE 13 - App.js : ecran a quatre etats'
$c = @'
import { useState } from 'react';
import { ActivityIndicator, Pressable, StyleSheet, Switch, Text, TextInput, View } from 'react-native';
import { API } from './src/config';
import { predire } from './src/service';

export default function App() {
  const [champs, setChamps] = useState({ montant: '1800', anciennete: '30', freq_24h: '4' });
  const [nuit, setNuit] = useState(true);
  const [enCours, setEnCours] = useState(false); // etat 2 : chargement
  const [resultat, setResultat] = useState(null); // etat 3 : resultat
  const [erreur, setErreur] = useState(null);     // etat 4 : erreur

  async function verifier() {
    setEnCours(true); setResultat(null); setErreur(null);
    try {
      setResultat(await predire(API, {
        montant: Number(champs.montant), anciennete: Number(champs.anciennete),
        freq_24h: Number(champs.freq_24h), nuit: nuit ? 1 : 0,
      }));
    } catch (e) {
      setErreur(e.message);
    } finally {
      setEnCours(false);
    }
  }

  const champ = (nom, libelle) => (
    <View key={nom}>
      <Text style={s.libelle}>{libelle}</Text>
      <TextInput style={s.saisie} keyboardType="numeric" value={champs[nom]}
        onChangeText={(v) => setChamps({ ...champs, [nom]: v })} />
    </View>
  );

  return (
    <View style={s.ecran}>
      <Text style={s.titre}>Controle de fraude</Text>
      <View style={s.corps}>
        {champ('montant', 'Montant (MAD)')}
        {champ('anciennete', 'Anciennete du compte (mois)')}
        {champ('freq_24h', 'Operations sur 24 h')}
        <View style={s.ligne}>
          <Text style={s.libelle}>Operation de nuit</Text>
          <Switch value={nuit} onValueChange={setNuit} />
        </View>
        <Pressable style={[s.bouton, enCours && s.inactif]} disabled={enCours} onPress={verifier}>
          {enCours ? <ActivityIndicator color="#fff" /> : <Text style={s.texteBouton}>Verifier</Text>}
        </Pressable>
        {resultat && (
          <View style={[s.carte, resultat.fraude ? s.rouge : s.vert]}>
            <Text style={s.verdict}>{resultat.fraude ? 'Fraude probable' : 'Transaction normale'}</Text>
            <Text>Probabilite : {resultat.probabilite}</Text>
            <Text style={s.petit}>modele {resultat.version_modele} - ref. {resultat.id_requete}</Text>
          </View>
        )}
        {erreur && <View style={[s.carte, s.rouge]}><Text style={s.verdict}>{erreur}</Text></View>}
      </View>
    </View>
  );
}

const s = StyleSheet.create({
  ecran: { flex: 1, backgroundColor: '#F2F5FB' },
  titre: { backgroundColor: '#1B2A5B', color: '#fff', fontSize: 20, fontWeight: 'bold',
    paddingTop: 54, paddingBottom: 14, paddingHorizontal: 20 },
  corps: { padding: 20 },
  libelle: { fontWeight: 'bold', color: '#22304F', marginTop: 12, marginBottom: 4 },
  saisie: { backgroundColor: '#fff', borderWidth: 1, borderColor: '#C9D4EC', borderRadius: 6,
    padding: 10, fontSize: 17 },
  ligne: { flexDirection: 'row', justifyContent: 'space-between', alignItems: 'center', marginTop: 8 },
  bouton: { backgroundColor: '#00B396', borderRadius: 8, padding: 14, alignItems: 'center',
    marginTop: 22 },
  inactif: { backgroundColor: '#7FC9BB' },
  texteBouton: { color: '#fff', fontSize: 17, fontWeight: 'bold' },
  carte: { marginTop: 20, padding: 14, borderRadius: 8 },
  vert: { backgroundColor: '#D6F1EA' },
  rouge: { backgroundColor: '#FDF1F0' },
  verdict: { fontWeight: 'bold', fontSize: 17, marginBottom: 4, color: '#22304F' },
  petit: { color: '#6B7791', marginTop: 4, fontSize: 13 },
});
'@
Write-Fichier $Mobile 'App.js' $c

# =============================================================================
# ETAPE 14 - Lancer l'application et la brancher sur l'API
# =============================================================================
Write-Etape "ETAPE 14 - npm run web (port 8083), l'application appelle l'API"
Start-Serveur 'expo' $Npm @('run', 'web', '--', '--port', '8083') $Mobile 'out'
Write-Host '  Expo prepare l application web (jusqu a 3 minutes la premiere fois)...' -ForegroundColor Yellow
$expoOk = Wait-Url 'http://localhost:8083' 180
Test-Resultat 'E14' 'Application web Expo servie sur http://localhost:8083' "$expoOk" 'True'
if ($expoOk) { $R.CapExpo = Save-Capture 'http://localhost:8083' (Join-Path $Captures 'mobile_formulaire.png') '430,860' 20000 }
else { $R.CapExpo = 'a faire' }

# =============================================================================
# ETAPE 15 - Partie D : l'API dans un conteneur
# =============================================================================
Write-Etape "ETAPE 15 - Partie D : l'API dans un conteneur Docker"
Stop-Serveur 'api2'          # libere le port 8000 (le sujet : Ctrl+C dans le terminal 1)
Invoke-Exe 'docker' @('build', '-t', 'fraude-api:tp11', '.') $ApiDir | Out-Null; Assert-Code 'docker build'
Invoke-Exe 'docker' @('run', '-d', '--name', 'fraude-tp11', '-p', '8000:8000', '--env-file', '.env', 'fraude-api:tp11') $ApiDir | Out-Null
Assert-Code 'docker run'
if (-not (Wait-Url 'http://localhost:8000/health' 90)) { throw 'Le conteneur ne repond pas : docker logs fraude-tp11' }
$ps = Invoke-Exe 'docker' @('ps', '--format', '{{.Names}}  {{.Status}}  {{.Ports}}') -Silencieux
Write-Host "  $(Find-Ligne $ps 'fraude-tp11')"
$predC = Invoke-Exe $Py @('appel.py', 'POST', 'http://localhost:8000/v1/predict', '--cle', $Cle) $ApiDir
$R.ConteneurBenali = ($predC -join ' ')
Test-Resultat 'E15' 'Conteneur : Mme Benali -> 0.8899' $R.ConteneurBenali '"probabilite":0\.8899'
$djC = (ConvertFrom-Controle (Invoke-Exe $Py @('outils\controle.py', 'benali', 'django_conteneur') -Silencieux))['Benali']
Test-Resultat 'E15' 'Django sans modification -> 0,8899 via le conteneur' $djC '0[,.]8899'

# =============================================================================
# ETAPE 16 - Suivre une prediction de bout en bout
# =============================================================================
Write-Etape 'ETAPE 16 - Trace : reference affichee = ligne prediction id= du journal'
$essaiC = ConvertFrom-Essai (Invoke-Exe 'node' @('--no-warnings', 'essai.mjs') $Mobile -Silencieux)
$R.RefApp    = if ($essaiC['1'] -match 'ref=([0-9a-f]{8})') { $Matches[1] } else { '?' }
$R.RefDjango = if ($djC -match 'reference ([0-9a-f]{8})') { $Matches[1] } else { '?' }
$logsC = (Invoke-Exe 'docker' @('logs', 'fraude-tp11') -Silencieux) -join "`n"
$R.LigneApp    = Find-Ligne ($logsC -split "`n") "prediction id=$($R.RefApp)"
$R.LigneDjango = Find-Ligne ($logsC -split "`n") "prediction id=$($R.RefDjango)"
Write-Host "  application : ref $($R.RefApp)    -> $($R.LigneApp)"
Write-Host "  Django      : ref $($R.RefDjango) -> $($R.LigneDjango)"
Test-Resultat 'E16' "Reference de l'application retrouvee dans docker logs" $R.LigneApp "id=$($R.RefApp)"
Test-Resultat 'E16' 'Reference du site Django retrouvee dans docker logs' $R.LigneDjango "id=$($R.RefDjango)"

# =============================================================================
# ETAPE 17 - Plan de tests
# =============================================================================
Write-Etape 'ETAPE 17 - Plan de tests (8 lignes)'
$P = @{}
# 1, 2, 3, 5 : la couche service est celle de l'ecran ; essai.mjs joue les memes appels
$P['1'] = $essaiC['1']; $P['2'] = $essaiC['2']; $P['3'] = $essaiC['3']; $P['5'] = $essaiC['5']
Test-Resultat 'E17' 'Test 1 : Mme Benali (verdict, 0.8899, version, reference)' $P['1'] 'probabilite=0\.8899 version=1\.0\.0 ref='
Test-Resultat 'E17' 'Test 2 : montant -5' $P['2'] 'Donnees saisies invalides'
Test-Resultat 'E17' 'Test 3 : mauvaise cle' $P['3'] 'Application non autorisee'
Test-Resultat 'E17' 'Test 5 : API muette' $P['5'] 'ne repond pas'

# 4 : conteneur arrete
Invoke-Exe 'docker' @('stop', 'fraude-tp11') | Out-Null
$e4 = ConvertFrom-Essai (Invoke-Exe 'node' @('--no-warnings', 'essai.mjs') $Mobile -Silencieux)
$d4 = (ConvertFrom-Controle (Invoke-Exe $Py @('outils\controle.py', 'benali', 'test4') -Silencieux))['Benali']
$P['4'] = "application : $($e4['1']) ; Django : $d4"
Test-Resultat 'E17' 'Test 4 : conteneur arrete, application -> Pas de connexion' $e4['1'] 'Pas de connexion'
Test-Resultat 'E17' 'Test 4 : conteneur arrete, Django -> Service indisponible' $d4 'indisponible'
Invoke-Exe 'docker' @('start', 'fraude-tp11') | Out-Null
$null = Wait-Url 'http://localhost:8000/health' 60

# 6 : conteneur sans origines autorisees (CORS)
Invoke-Exe 'docker' @('rm', '-f', 'fraude-tp11') -Silencieux | Out-Null
Invoke-Exe 'docker' @('run', '-d', '--name', 'sans-cors', '-p', '8000:8000', '-e', "API_KEY=$Cle", 'fraude-api:tp11') $ApiDir | Out-Null
$null = Wait-Url 'http://localhost:8000/health' 60
$cors6 = Invoke-Exe $Py @('verifier_cors.py') $ApiDir
$logs6 = Invoke-Exe 'docker' @('logs', 'sans-cors') -Silencieux
$opt6  = Find-Ligne $logs6 'OPTIONS /v1/predict'
$P['6'] = "verifier_cors : 8083 $((Find-Ligne $cors6 '8083') -replace '.*->\s*','') ; journal : $opt6"
Test-Resultat 'E17' 'Test 6 : sans CORS, 8083 REFUSEE' (Find-Ligne $cors6 '8083') 'REFUSEE'
Test-Resultat 'E17' 'Test 6 : journal "origines ... AUCUNE" et OPTIONS 400' (($logs6 -join ' ')) 'AUCUNE.*OPTIONS /v1/predict HTTP/1\.1" 400'
Invoke-Exe 'docker' @('rm', '-f', 'sans-cors') -Silencieux | Out-Null
Invoke-Exe 'docker' @('run', '-d', '--name', 'fraude-tp11', '-p', '8000:8000', '--env-file', '.env', 'fraude-api:tp11') $ApiDir | Out-Null
$null = Wait-Url 'http://localhost:8000/health' 60

# 7 : Django, montant -5 -> refuse, aucune ligne dans le journal
$avant = ([regex]::Matches(((Invoke-Exe 'docker' @('logs', 'fraude-tp11') -Silencieux) -join "`n"), 'prediction id=')).Count
$d7 = (ConvertFrom-Controle (Invoke-Exe $Py @('outils\controle.py', 'moins5', 'test7') -Silencieux))['montant -5']
$apres = ([regex]::Matches(((Invoke-Exe 'docker' @('logs', 'fraude-tp11') -Silencieux) -join "`n"), 'prediction id=')).Count
$P['7'] = "$d7 ; lignes prediction du journal : $avant avant, $apres apres"
Test-Resultat 'E17' 'Test 7 : Django -5 refuse par le formulaire' $d7 'superieure ou egale'
Test-Resultat 'E17' 'Test 7 : aucune nouvelle ligne dans le journal' "$($apres - $avant)" '^0$'

# 8 : telephone en mode avion -> manuel
$P['8'] = 'a faire a la main (Expo Go sur le telephone, mode avion)'

# =============================================================================
# ETAPE 18 - Livrer le projet : README, .gitignore, bilan, reponses
# =============================================================================
Write-Etape 'ETAPE 18 - Livraison : README.md, .gitignore, bilan-tp11.md'
$c = @'
# TP 11 - Projet fraude : modele + API REST + applications web et mobile

## API (dossier api/, port 8000)
    cd api
    uvicorn api.main:app --host 0.0.0.0 --port 8000 --env-file .env
ou dans un conteneur :
    docker build -t fraude-api:tp11 api
    docker run -d --name fraude-tp11 -p 8000:8000 --env-file api/.env fraude-api:tp11
Le fichier api/.env (non commite) contient API_KEY et ORIGINES_WEB : les pages web
autorisees a appeler l'API, separees par des virgules (8083 Expo, 8082 Flutter web).
Apres toute modification de .env : redemarrer l'API. Verification : python verifier_cors.py

## Applications web (depuis ce dossier)
    Flask  (modele dans le site) : flask --app web_flask/app run --port 5000
    Django (appelle l'API)       : cd web_django ; python manage.py migrate
                                   python manage.py runserver 8090
    Historique Django            : http://localhost:8090/admin/ (python manage.py createsuperuser)

## Application mobile
Parcours choisi : React Native : app_mobile/
Adresse et cle de l'API : src/config.js
    React Native : cd app_mobile ; npm run web -- --port 8083   (ou npx expo start + Expo Go)

## Contrat
POST /v1/predict, en-tete X-API-Key
envoi   : {montant, anciennete, freq_24h, nuit}
reponse : {fraude, probabilite, version_modele, id_requete}
Test : Mme Benali (1800, 30, 4, 1) -> probabilite 0.8899

## Ports
8000 API   5000 Flask   8090 Django   8083 Expo web   8082 Flutter web   8998 serveur muet
Note : le sujet utilise 8080 (Django) et 8081 (Expo) ; ces ports sont pris sur ce poste
par un autre projet, d'ou 8090 et 8083 (ORIGINES_WEB adapte en consequence).

## Tout en une fois (Windows)
    PowerShell ISE : ouvrir lancer-tp11.ps1, F5     arret : .\lancer-tp11.ps1 -Nettoyer
'@
Write-Fichier $Projet 'README.md' $c

$c = @'
api/.env
db.sqlite3
node_modules/
.expo/
dist/
.dart_tool/
build/
__pycache__/
logs/
captures/*.html
_trash/
'@
Write-Fichier $Projet '.gitignore' $c

# --- bilan, rempli avec les valeurs obtenues -------------------------------------
function Format-Cellule($t) { if (-not $t) { return '(rien)' }; return ("$t" -replace '\|', '/').Trim() }
$ok = { param($m, $motif) if ("$m" -match $motif) { 'oui' } else { 'NON' } }
$lignesPlan = @(
    @('1', 'Mme Benali',           'verdict, 0.8899, version, reference',  'probabilite=0\.8899', 'captures/mobile_formulaire.png + capture resultat a faire'),
    @('2', 'montant = -5',         'Donnees saisies invalides.',           'invalides',           'a faire'),
    @('3', 'mauvaise cle',         'Application non autorisee.',           'non autorisee',       'a faire'),
    @('4', 'conteneur arrete',     'Pas de connexion / Service indisponible', 'Pas de connexion.*indisponible', 'a faire'),
    @('5', 'API muette',           'Le service ne repond pas, reessayez.', 'ne repond pas',       'a faire'),
    @('6', 'sans CORS (web)',      'Pas de connexion au service.',         'REFUSEE',             'a faire (console F12)'),
    @('7', 'Django, montant -5',   'refuse, aucune ligne dans le journal', 'superieure.*0 avant|superieure', $R.CapDjango[1]),
    @('8', 'mode avion (tel.)',    'Pas de connexion au service.',         'xxxx',                'a faire')
) | ForEach-Object {
    $obtenu = Format-Cellule $P[$_[0]]
    $verdict = if ($_[0] -eq '8') { 'a faire' } else { & $ok $P[$_[0]] $_[3] }
    "| $($_[0]) | $($_[1]) | $($_[2]) | $verdict : $obtenu | $($_[4]) |"
}

$bilan = @"
# TP 11 - Bilan
Parcours mobile : React Native     Appareil : navigateur (Expo web, port 8083)
Ports : Django 8090 et Expo 8083 au lieu de 8080 et 8081 (deja pris sur ce poste par un autre projet).
(genere par lancer-tp11.ps1 le $(Get-Date -Format 'yyyy-MM-dd HH:mm') ; colonnes "Obtenu" = sorties reelles)

## Contrat (etape 3)
| Champ envoye | Type  | Bornes            |   | Champ renvoye  | Type  |
|--------------|-------|-------------------|---|----------------|-------|
| montant      | float | > 0 et <= 1000000 |   | fraude         | bool  |
| anciennete   | int   | 0 a 600 (mois)    |   | probabilite    | float |
| freq_24h     | int   | 0 a 500           |   | version_modele | str   |
| nuit         | int   | 0 ou 1            |   | id_requete     | str   |

Codes : 200 prediction ; 401 cle absente ou invalide (en-tete X-API-Key) ;
422 donnees invalides (hors bornes, champ manquant ou inconnu) ; 429 plus de 60 requetes/minute.
Adresse du poste : $($R.Ip)  ->  GET http://$($R.Ip):8000/health : $(Format-Cellule $R.HealthIp)

## Flask et Django (etapes 4 a 9)
| Test        | Flask v1 | Flask v2 | Django |
|-------------|----------|----------|--------|
| Mme Benali  | $(Format-Cellule $R.FlaskV1['Benali']) | $(Format-Cellule $R.FlaskV2['Benali']) | $(Format-Cellule $R.Django['Benali']) |
| montant = -5 | $(Format-Cellule $R.FlaskV1['montant -5']) | $(Format-Cellule $R.FlaskV2['montant -5']) | $(Format-Cellule $R.Django['montant -5']) |
| API arretee | (sans objet) | (sans objet) | $(Format-Cellule $R.DjangoPanne) |

Autres essais Django : 250/84/1/jour -> $(Format-Cellule $R.Django['250, 84, 1, jour']) ;
12000/2/15/nuit -> $(Format-Cellule $R.Django['12000, 2, 15, nuit'])
Flask v1, montant abc -> $(Format-Cellule $R.FlaskV1['montant abc'])
Captures : $(($R.CapFlask + $R.CapDjango) -join ', ') ; administration Django : a faire.

## Couche service sans ecran (etape 12)
| Cas | Obtenu |
|-----|--------|
| 1. dossier Benali | $(Format-Cellule $R.Essai['1']) |
| 2. montant = -5   | $(Format-Cellule $R.Essai['2']) |
| 3. mauvaise cle   | $(Format-Cellule $R.Essai['3']) |
| 4. API arretee    | $(Format-Cellule $R.Essai['4']) |
| 5. API muette (3 s) | $(Format-Cellule $R.Essai['5']) |

## Plan de tests (etape 17)
| # | Test | Message attendu | Obtenu | Capture |
|---|------|-----------------|--------|---------|
$($lignesPlan -join "`r`n")

Tests 1, 2, 3, 5 joues par la couche service (essai.mjs : memes appels que l'ecran) ;
a rejouer dans l'ecran http://localhost:8083 pour les captures.

## Trace (etape 16)
Reference application : $($R.RefApp)    Reference Django : $($R.RefDjango)
Lignes du journal (docker logs fraude-tp11) :
    $($R.LigneApp)
    $($R.LigneDjango)
"@
Write-Fichier $Projet 'bilan-tp11.md' $bilan

$c = @'
# TP 11 - Questions du compte rendu : BROUILLON a relire et reformuler

1. Le modele ne connait que des nombres : -5 est un float valide, il applique ses
   calculs sans notion de "montant possible". Un modele ne valide pas ses entrees.
   Verifications maintenant : navigateur (input number min=0.01 de Django), Flask v2
   (BORNES), formulaire Django (forms.py min_value/max_value), API (Pydantic : Field
   gt/ge/le, extra="forbid" -> 422) ; l'application mobile s'appuie sur le 422 de l'API.

2. Flask embarque model.pkl : chaque nouvelle version oblige a recopier le modele et a
   redeployer chaque application (risque de versions differentes en meme temps).
   Django appelle l'API : on redeploie seulement l'API, les applications ne changent
   pas tant que le contrat est le meme, et version_modele dit quelle version a repondu.
   En contrepartie : dependance au reseau et a la disponibilite de l'API.

3. models.py : la table Verification ; forms.py : champs et bornes, valides par Django ;
   views.py : la logique (valider, appeler l'API, enregistrer, afficher) ; urls.py :
   quelle adresse appelle quelle vue ; admin.py : l'historique dans l'administration.
   La base garde les donnees metier (montant, anciennete, nuit, date, verdict) pour
   l'historique de la banque ; le journal de l'API ne garde que id, version, proba, duree :
   minimisation des donnees personnelles, le journal est technique.

4. CORS est une regle du navigateur : une page servie par localhost:8083 ne peut lire la
   reponse d'une autre origine (localhost:8000) que si celle-ci l'autorise
   (Access-Control-Allow-Origin, apres une pre-verification OPTIONS). Django appelle
   l'API de serveur a serveur et l'application sur telephone n'est pas une page web :
   pas de navigateur, donc pas de CORS. Page sur 8090 : ajouter http://localhost:8090
   a ORIGINES_WEB dans api/.env puis redemarrer l'API (jamais "*").

5. Dans l'emulateur, localhost designe l'emulateur lui-meme. 10.0.2.2 est l'alias du
   poste qui n'existe que dans l'emulateur : dans Chrome, l'appel attend jusqu'au delai
   puis echoue. kIsWeb vaut true dans le navigateur, config.dart choisit alors localhost.
   Vrai telephone : l'adresse du poste sur le meme wifi (http://192.168.x.y:8000).

6. Pour verifier la logique (les 5 situations) seule, vite et de facon reproductible,
   sans ecran : si l'ecran echoue ensuite, on sait que la cause est dans l'ecran.
   Sans delai, au cas 5 l'appel attendrait indefiniment : chargement sans fin, bouton
   bloque, aucun message.

7. Formulaire (repos), chargement (enCours), resultat, erreur. Le bouton est desactive
   pendant l'appel pour eviter les doubles envois (deux predictions, quota de 60/min
   consomme) et montrer que la demande est en cours.

8. Le contrat : meme adresse et port, meme route POST /v1/predict, memes champs,
   meme en-tete X-API-Key ; la cle et les origines sont fournies au lancement (.env),
   pas ecrites dans l'image. Seule la facon de lancer l'API a change.

9. Elle reste secrete cote serveur (Django la lit dans .env, le navigateur ne la voit
   jamais). Dans une application livree, elle est lisible (APK, bundle JS) : elle
   identifie l'application, elle ne l'authentifie pas. Grand public : authentification
   des utilisateurs (OAuth2/OpenID Connect, jetons courts), un serveur intermediaire
   qui garde la vraie cle, limite de debit par utilisateur, attestation de l'application
   (Play Integrity, App Attest), rotation et revocation des cles.

10. Cote API : HTTPS avec un certificat valide (proxy inverse ou plateforme cloud),
    ORIGINES_WEB de production. Cote application : adresse https://..., retirer
    usesCleartextTraffic du manifeste, plus jamais 10.0.2.2 ni une IP locale.
'@
Write-Fichier $Projet 'reponses-questions.md' $c

# Git : on prepare (git add), on ne commite pas : a vous de relire puis de commiter
$aAjouter = @('README.md', '.gitignore', 'bilan-tp11.md', 'reponses-questions.md', 'lancer-tp11.ps1',
              'outils', 'muet.py', 'api', 'web_flask', 'web_django', 'app_mobile') |
            Where-Object { Test-Path -LiteralPath (Join-Path $Projet $_) }
Invoke-Exe 'git' (@('add', '--') + $aAjouter) $Projet | Out-Null
$suivis = Invoke-Exe 'git' @('status', '--short', '--', '.') $Projet -Silencieux
$fuite = @($suivis) | Where-Object { $_ -match '^[AM].*(\.env|sqlite)' }
Test-Resultat 'E18' 'api/.env et db.sqlite3 NE sont PAS suivis par Git' "$(@($fuite).Count)" '^0$'

# =============================================================================
# RESUME
# =============================================================================
Write-Etape 'RESUME'
$nOk = @($script:Resultats | Where-Object OK).Count
$nKo = @($script:Resultats | Where-Object { -not $_.OK }).Count
$script:Resultats | Format-Table Etape, OK, Test -AutoSize | Out-String | Write-Host
$couleur = if ($nKo -eq 0) { 'Green' } else { 'Red' }
Write-Host "  $nOk controles OK, $nKo en echec." -ForegroundColor $couleur

Write-Host @"

  Toujours en marche : API (conteneur fraude-tp11, port 8000), Django (8090),
  application Expo (8083), serveur muet (8998).

  A FAIRE A LA MAIN (le script ne peut pas le faire a votre place) :
   1. http://localhost:8083 : Verifier (Benali), puis montant -5 -> captures des 4 etats.
      Tests 3 et 5 dans l'ecran : modifier app_mobile\src\config.js (cle / port 8998).
   2. http://localhost:8090/admin/ (compte prof) -> Verifications : capture de l'historique.
   3. Test 6 dans le navigateur (console F12) :
        docker rm -f fraude-tp11
        docker run -d --name sans-cors -p 8000:8000 -e API_KEY=$Cle fraude-api:tp11
      puis Verifier dans http://localhost:8083, capture, et remettre :
        docker rm -f sans-cors
        docker run -d --name fraude-tp11 -p 8000:8000 --env-file api\.env fraude-api:tp11
   4. Test 8 (facultatif) : npx expo start dans app_mobile, Expo Go, config.js avec
      http://$($R.Ip):8000, mode avion.
   5. Relire et REFORMULER reponses-questions.md, completer les captures dans bilan-tp11.md.
   6. Arret de tout : & '$Projet\lancer-tp11.ps1' -Nettoyer

  Git : les fichiers sont ajoutes (git add), pas commites. Apres relecture :
     git commit -m "TP11: API CORS, sites Flask et Django, application React Native, conteneur et plan de tests"
     git push
"@ -ForegroundColor Yellow

Start-Process 'http://localhost:8083'
Start-Process 'http://localhost:8090'
