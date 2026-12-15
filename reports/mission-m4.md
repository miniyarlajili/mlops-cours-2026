# Mission autonome — Lab 4 : une image encore plus légère

Binôme : Minyar Lajili (travail seul) · Dataset : `german-credit`

## 1. Le problème

L'image `scoring-api` (1.0.0) pèse 535 Mo en taille affichée et 125,2 Mo en `.Size` (celle que lit
`check.sh`). Plus de la moitié vient des dépendances copiées dans `/deps` (276 Mo), et une bonne
part de ces dépendances ne sert jamais à répondre aux requêtes : **pandas** (importé seulement
parce que `src/dataset_config.py` l'importe en tête de fichier) et les **dossiers de tests** des
paquets installés.

## 2. La démarche

**Mesure de départ** (`docker history` puis `du` dans le conteneur) :

```text
276MB   COPY /deps /deps                       <- la plus grosse couche
41.4MB  python:3.12-slim (installation de Python)
...
75  /deps/pandas        67  /deps/onnxruntime   43  /deps/numpy   27  /deps/numpy.libs
17  /deps/uvloop         5  /deps/pydantic_core  3  /deps/tzdata   3  /deps/pytz  ...
53 Mo de dossiers tests/ dans /deps ; 58 Mo de __pycache__
```

**Analyse.** `packaging/app/serve.py` travaille en numpy (« construire un DataFrame coûte ~50×
plus cher que l'inférence ») : il n'utilise pas pandas. Mais il importe `src.dataset_config`, qui
fait `import pandas as pd` au chargement, d'où `pandas==2.3.3` dans `packaging/requirements.txt`
(avec `pytz` et `tzdata`). Dans `dataset_config.py`, pandas ne sert que dans trois méthodes
utilisées à l'entraînement (`groups`, `sensitive_frame`, `read_xy`) ; ailleurs, ce sont des
annotations de type, déjà différées par `from __future__ import annotations`.

**Leviers appliqués (deux, mesurés ensemble sur l'image finale) :**

1. Import de pandas **seulement là où il sert** dans `src/dataset_config.py` (bloc
   `if TYPE_CHECKING:` pour les annotations, `import pandas as pd` dans les trois méthodes), puis
   pandas retiré de `packaging/requirements.txt`. Le code d'entraînement ne change pas de
   comportement (il a pandas dans son environnement).
2. Dans le stage builder du `Dockerfile`, suppression des dossiers `tests/` des paquets
   installés (`find /deps -depth -type d -name tests -exec rm -rf {} +`), dans le même `RUN` que
   le `pip install`, donc ils n'arrivent jamais dans l'image finale.

**Leviers écartés :**
- supprimer les `__pycache__` (58 Mo) : l'image a `PYTHONDONTWRITEBYTECODE=1`, Python
  recompilerait tous les modules à chaque démarrage. Ça rallongerait le démarrage à froid
  (important pour le scale-to-zero du Lab 5) ;
- une base Alpine : onnxruntime ne publie pas de roue pour musl ;
- une base distroless : elle est en Python 3.11, il faudrait reconstruire toutes les
  dépendances pour une autre version et ce serait un plus gros changement (et il n'y a plus de
  shell pour déboguer).

## 3. La preuve

Image construite sous un autre tag pour ne pas toucher à la 1.0.0 publiée :
`docker build -f packaging/Dockerfile -t scoring-api:mission --build-arg VERSION=1.0.0 --build-arg MODEL_VERSION=9 .`

| Image | Taille affichée | `.Size` (inspect) | Utilisateur |
|---|---|---|---|
| `localhost:5001/scoring-api:1.0.0` (avant) | 535 Mo | 125 184 804 octets | `10001:10001` |
| `scoring-api:mission` (après) | 407 Mo | 99 019 989 octets | `10001:10001` |
| **Gain** | **−23,9 %** | **−20,9 %** | toujours non-root |

Mêmes réponses (deux conteneurs côte à côte, 200 vraies demandes de
`packaging/sample_request.py -n 200`) :

```text
{"status":"ok","model_loaded":true}          <- /health, avant et après
requête invalide : HTTP 422                  <- avant et après
demandes : 200 | réponses JSON identiques : True | écart max des probabilités : 0.0 | décisions identiques : 200
uid=10001(ml) gid=10001(ml) groups=10001(ml) <- docker exec s-new id
pandas présent : False                       <- dans l'image après
```

Le code d'entraînement marche toujours : `load_config().read_xy("data/processed/test.csv")` →
`(200, 20)`, et `sensitive_frame` → 3 attributs sensibles, `ruff check` sans erreur. Après le
changement, `make check-m4` : **16/16 vérifications OK**.

## 4. Les limites

- L'image publiée `localhost:5001/scoring-api:1.0.0` n'a pas été remplacée : un tag publié est
  immuable (Lab 5). La version allégée devra être publiée sous un nouveau tag (par exemple
  `1.1.0`) et passer par le canary du Lab 5.
- Le gain est mesuré sur la taille, pas sur le temps de démarrage (non mesuré). Sans pandas,
  l'import de l'API devrait plutôt être plus rapide, mais ce n'est pas prouvé ici.
- Si quelqu'un ajoute plus tard un `import pandas` en tête de `dataset_config.py`, l'API plantera
  au démarrage. Le check `/health` du Lab 4 le verrait, mais un test unitaire « l'API s'importe
  sans pandas » serait plus sûr.
- onnxruntime (67 Mo) et numpy (70 Mo) restent les plus gros postes. On ne peut pas aller beaucoup
  plus loin sans changer de base ou compiler un onnxruntime réduit.
