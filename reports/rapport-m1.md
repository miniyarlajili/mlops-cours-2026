# Rapport — Lab 1 : versioning des données et des modèles

Binôme : Minyar Lajili (travail seul) · Dataset : `german-credit`

## 1. Objectif

Rendre le projet de credit scoring reproductible : versionner les données avec DVC, suivre les entraînements dans MLflow, enregistrer et promouvoir le modèle dans le Model Registry, et déclarer les features dans un feature store Feast. Livrable : fork avec pipeline DVC + registry MLflow (alias `@champion`) + feature store Feast. PR #2 fusionnée dans le fork.

## 2. Pipeline DVC

Le pipeline `dvc.yaml` a 4 stages : `download` → `prepare` → `train` → `evaluate`.

- `download` récupère le dataset UCI German Credit dans `data/raw/dataset.csv`.
- `prepare` crée un identifiant `request_id`, fait un split stratifié (20 % de test, graine 42, d'après `dataset.yaml`) et écrit `train.csv`, `test.csv` et `features.parquet` (source de Feast).
- `train` entraîne le modèle choisi dans `params.yaml` (régression logistique, `C` = 0.1, `class_weight` = balanced).
- `evaluate` écrit `reports/metrics.json` (métriques suivies par DVC).

Les données sont poussées sur un remote S3 (`s3://dvc-store/scoring`, SeaweedFS sur `localhost:8333`). Les identifiants restent dans la config locale, jamais commitée. `dvc repro` ne relance que les stages dont une dépendance a changé. La procédure de reproduction est écrite dans `NOTES.md`.

## 3. Expériences MLflow et grid search

`src/train.py` logge dans l'expérience `scoring` : les hyperparamètres, le seuil de décision, les métriques et le modèle. Le seuil de décision n'est pas 0,5 : c'est celui qui minimise le **coût métier** de `dataset.yaml` (faux négatif = 5, faux positif = 1). Il voyage avec le modèle dans ses métadonnées.

`src/grid_search.py` lance **22 runs** : 1 modèle naïf (dummy, référence), 8 régressions logistiques (4 valeurs de `C` × 2 `class_weight`), 9 Random Forest (3 `n_estimators` × 3 `max_depth`) et 4 Gradient Boosting (2 × 2).

## 4. Registry et promotion

`src/promote.py` prend le meilleur run selon la métrique primaire (`roc_auc`), l'enregistre comme nouvelle version de `scoring-model` (sans doublon si le run est déjà enregistré) et pose l'alias `@challenger`. L'alias `@champion` n'est posé **que si** la ROC AUC atteint le seuil de qualité `promotion_threshold` = 0.70. Sinon le champion reste inchangé. Chaque version reçoit des tags : score, `validation_status` (passed/failed) et `data_md5` (lien avec la version des données). Les alias remplacent les « stages » dépréciés de MLflow.

## 5. Feature store Feast

`features/definitions.py` est construit depuis `dataset.yaml` (aucune colonne en dur) : entité `request` (clé `request_id`), source hors ligne `features.parquet`, vue `request_features` (7 features numériques + 13 catégorielles) et service `scoring_v1`. Registre et store en ligne en SQLite, store hors ligne en Parquet (`feast apply`).

## 6. Résultats

Modèle du pipeline DVC (régression logistique), sur 200 demandes de test (`reports/metrics.json`) :

| Métrique | Valeur |
|---|---|
| ROC AUC | 0.8094 |
| Average precision | 0.6463 |
| F1 | 0.5699 |
| Précision | 0.4206 |
| Rappel | 0.8833 |
| Accuracy | 0.6 |
| Seuil de décision | 0.3182 |
| Coût métier | 108 |
| Matrice de confusion | TN 67, FP 73, FN 7, TP 53 |

La ROC AUC (0.8094) dépasse le seuil de promotion (0.70). Le seuil bas favorise le rappel : seulement 7 mauvais payeurs acceptés, au prix de 73 bons payeurs refusés, ce qui est logique car un faux négatif coûte 5 fois plus cher. Les scores des autres runs de la grid search ne sont pas recopiés ici (consultables dans MLflow).

## 7. Difficultés et apprentissages

- Le `dvc.lock` régénéré sur un autre cluster change (hash du modèle) : il ne faut pas le commiter dans ce cas (noté dans `NOTES.md`).
- Avec MLflow 3, le modèle d'un run est un « LoggedModel » (`models:/m-...`) : il faut l'enregistrer à partir de cet identifiant.
- J'ai appris à séparer le contrat des données (`dataset.yaml`) des paramètres (`params.yaml`), à relier données, code et modèle (DVC + tags MLflow), et à mettre un seuil de qualité automatique avant la promotion.
