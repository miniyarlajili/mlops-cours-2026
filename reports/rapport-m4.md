# Rapport — Lab 4 : packaging du modèle

Binôme : étudiant ITBS (travail seul) · Dataset : `german-credit` · Modèle : `scoring-model` v 9 (alias `champion`)

## 1. Comparatif des tailles

Deux tailles sont mesurées sur cette machine (Docker utilise le magasin containerd) : « affichée » = colonne SIZE de `docker images` (contenu décompressé sur le disque), « `.Size` » = champ `.Size` de `docker image inspect` (celui que lit `check.sh`).

| Image | Taille affichée | `.Size` (inspect) | CVE HIGH + CRITICAL (Trivy 0.75.0) |
|---|---|---|---|
| `scoring-api:naive` | 2,23 Go | 601 Mo | 484 (HIGH 478, CRITICAL 6) |
| `scoring-api:optimized` | 535 Mo | 125 Mo | 54 (HIGH 54, CRITICAL 0) |
| `scoring-api:bentoml` | 1,44 Go | 366 Mo | 117 (HIGH 116, CRITICAL 1) |

Remarque : la taille affichée de l'image naïve (2,23 Go) est plus grande que les 1,3 à 1,6 Go annoncés dans l'énoncé ; c'est la valeur réellement mesurée ici. L'image optimisée dépasse 500 Mo en taille affichée mais reste à 125 Mo en `.Size` : la vérification de `check.sh` utilise `.Size`.

## 2. Comparatif des latences

Mesure : 1000 appels par backend après 10 appels de chauffe, machine virtuelle x86_64, Python 3.12.15, une seule ligne par appel (sauf `onnx_batch_100` : 100 lignes).

| Backend | P50 (ms) | P95 (ms) | P99 (ms) |
|---|---|---|---|
| sklearn_pipeline | 3.463 | 3.991 | 8.349 |
| onnx_python | 0.083 | 0.097 | 0.103 |
| onnx_batch_100 | 0.305 | 0.330 | 0.358 |

ONNX est environ 41,7 fois plus rapide que scikit-learn (P50, 1 ligne).

Test de charge Locust (optionnel) sur l'image optimisée : 100 utilisateurs, 30 s, 9 912 requêtes, 0 échec, environ 345 requêtes par seconde, médiane 200 ms (la VM est très chargée, ces chiffres sont donc pessimistes).

## 3. Interprétation

- Image optimisée plus petite : base `python:3.12-slim` au lieu de `python:3.12` complète, build en deux étapes (pip et ses caches restent dans le builder, seul `/deps` est copié), et uniquement les dépendances de serving (pas de MLflow, scikit-learn ni skl2onnx). Le `.dockerignore` en liste blanche empêche aussi d'embarquer `.git`, les données et surtout `.env`.
- ONNX plus rapide : scikit-learn a un coût fixe par appel (validation du DataFrame, sélection des colonnes par nom, un appel Python par transformateur du pipeline). ONNX Runtime exécute un graphe déjà compilé, sans ce surcoût. Un lot de 100 lignes coûte 0,305 ms, soit moins de 4 fois le coût d'une ligne seule : le coût fixe domine.
- Trivy : l'image slim optimisée a environ 9 fois moins de CVE HIGH/CRITICAL que la naïve (54 contre 484) et aucune CRITICAL ; l'image BentoML est entre les deux (117). Moins de paquets dans l'image = moins de failles. ModelScan : le fichier ONNX est « non analysé » (skipped), aucun problème trouvé : le format ONNX est un graphe de données sans exécution de code. Le pickle piégé `malicious.pkl` est détecté en CRITICAL (`system` du module `posix`), alors que `model.pkl` seul ne pose pas de problème. Un pickle peut donc exécuter du code au chargement ; ne jamais charger un pickle non fiable.

## 4. Choix recommandé

L'image `scoring-api:optimized` (FastAPI + ONNX Runtime). Elle est la plus petite (125 Mo en `.Size`), la plus rapide (P50 0,083 ms contre 3,463 ms), la moins vulnérable (54 CVE, 0 CRITICAL), tourne en utilisateur non-root (uid 10001), a un HEALTHCHECK et n'embarque aucun secret. Elle est publiée dans le registry local en `localhost:5001/scoring-api:1.0.0`. L'image naïve (root, `.env` dedans) ne doit jamais être poussée.

## 5. Pistes d'amélioration

- Quantization INT8 du modèle ONNX (non mesuré ici).
- Image distroless (moins de paquets, donc moins de CVE) (non mesuré).
- Précharger le modèle dans un Init Container Kubernetes pour mettre à jour le modèle sans reconstruire l'image.
- Mettre à jour la base slim et les dépendances pour réduire les 54 CVE HIGH restantes.
