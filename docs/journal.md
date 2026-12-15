# Journal de bord du binôme

<!--
Mode d'emploi (à garder en tête du fichier) :
- Une entrée par séance (et par session de travail importante hors séance), la plus récente en bas.
- 3 à 5 lignes : qui a piloté, ce qui a été fait, ce qui a bloqué ou ce qui a été appris,
  la prochaine étape. Pas de roman : c'est un outil de pilotage, pas un rapport.
- Titre d'entrée au format exact « ## S<n> — AAAA-MM-JJ — <sujet> » (date réelle) :
  le pré-contrôle de rendu (make check-m10) compte les entrées datées.
- Liez les PR, issues et ADR (#12, docs/adr/0003-...). Les problèmes non résolus restent
  visibles : c'est précisément ce qui aide l'enseignant à vous débloquer.
- L'entrée d'exemple ci-dessous (date AAAA-MM-JJ) n'est pas comptée ; supprimez-la
  quand vous aurez écrit la vôtre.
-->

**Binôme :** @miniyarlajili (Minyar Lajili), travail seule
**Repo :** https://github.com/miniyarlajili/mlops-cours-2026
**Dataset :** german-credit (fil rouge)
**Extensions :** [À compléter au plus tard en fin de S5 : @pseudo-1 → ext/<nom> · @pseudo-2 → ext/<nom>]

<!-- Vos entrées commencent ici. Modèle :

## S1 — AAAA-MM-JJ — Lab 0 : setup

- **Pilote / copilote :**
- **Fait :**
- **Bloqué / appris :**
- **Prochaine étape :**

-->

## S1 — 2026-11-13 — Lab 0 : setup

- **Pilote / copilote :** @miniyarlajili (seule)
- **Fait :** VM Vagrant Ubuntu 24.04, cluster kind `mlops-lab` (3 nœuds), SeaweedFS, MLflow, registry `localhost:5001` ; test de fumée MLflow ; `make check-m0` vert ; PR #1 fusionnée.
- **Bloqué / appris :** disque C: presque plein et VirtualBox lent : port-forwards perdus au redémarrage, `kind load` capricieux (contourné par `make preload`).
- **Prochaine étape :** Lab 1 (DVC, MLflow, registry, Feast).

## S2 — 2026-11-18 — Lab 1 : versioning

- **Pilote / copilote :** @miniyarlajili (seule)
- **Fait :** pipeline DVC download → prepare → train → evaluate, remote S3 ; grid search (22 runs) ; promotion par alias `@champion` avec seuil de qualité (ROC AUC 0.8094 ≥ 0.70) ; feature store Feast ; PR #2 fusionnée. Rapport : `reports/rapport-m1.md`.
- **Bloqué / appris :** MLflow 3 enregistre les modèles comme « LoggedModel » ; le seuil de décision (0.3182) minimise le coût métier et voyage avec le modèle.
- **Prochaine étape :** Lab 2 (orchestration KFP / Airflow).

## S3 — 2026-11-25 — Lab 2 : pipelines

- **Pilote / copilote :** @miniyarlajili (seule)
- **Fait :** image `scoring-pipeline`, pipeline KFP `scoring-pipeline` et DAG Airflow `scoring_dag` (6 étapes), retries / ressources / cache ; `make check-m2` 19/19 ; rapport comparatif `reports/rapport-m2.md`.
- **Bloqué / appris :** VM trop chargée (runs longs, nœuds NotReady) ; KFP plus verbeux mais typé et avec cache, Airflow plus court à écrire.
- **Prochaine étape :** Lab 3 (validation).

## S4 — 2026-12-09 — Lab 3 : validation

- **Pilote / copilote :** @miniyarlajili (seule)
- **Fait :** contrat Great Expectations généré depuis `dataset.yaml`, drift KS/χ² + PSI, validation du modèle (Evidently + tests comportementaux), 3 gates dans KFP ; `make check-m3` 20/20. Mission : colonnes `age`/`duration` inversées acceptées → règle sur la moyenne (67 → 74 expectations), `reports/mission-m3.md`.
- **Bloqué / appris :** des bornes larges ne voient pas une erreur qui garde chaque valeur plausible.
- **Prochaine étape :** Lab 4 (packaging).

## S5 — 2026-12-09 — Lab 4 : packaging

- **Pilote / copilote :** @miniyarlajili (seule)
- **Fait :** export ONNX (41× plus rapide que scikit-learn), image multi-stage non-root `scoring-api:1.0.0` dans le registry, BentoML, Trivy, ModelScan ; `make check-m4` 16/16 ; `reports/rapport-m4.md`. Mission : image −21 % (`.Size`) en retirant pandas et les tests des paquets, mêmes prédictions (`reports/mission-m4.md`).
- **Bloqué / appris :** un pickle peut exécuter du code au chargement ; l'image n'a besoin que de ce qui sert à répondre.
- **Prochaine étape :** Lab 5 (KServe).

## S6 — 2026-12-14 — Lab 5 : serving KServe

- **Pilote / copilote :** @miniyarlajili (seule)
- **Fait :** KServe + Knative + Kourier dans le cluster du cours ; ISVC `scoring-model` (seuil 0.3182 = champion v9) ; autoscaling KPA, scale-to-zero (121 s, démarrage à froid 5,07 s) ; Locust 100/500/1000 users (plafond ≈ 340 requêtes/s) ; canary 2.0.0 90/10 (183/17) puis promotion ; `make check-m5` 14/14 ; `reports/rapport-m5.md`, `reports/mission-m5.md`.
- **Bloqué / appris :** VM figée après une mise en veille de Windows (reset + `fsck`) ; le goulot est le CPU de la VM partagé avec Locust, pas le nombre de pods ; `minReplicas: 3` gagne 12,5 % sur le P95.
- **Prochaine étape :** Lab 6 (CI/CD). À garder pour le mini-projet : `minReplicas: 1` aux heures ouvrées (ADR à écrire).
