# Rapport — Lab 5 : serving avec KServe

Binôme : Minyar Lajili (travail seul) · Dataset : `german-credit` · Modèle : `scoring-model` v 9 (alias `champion`) ·
Seuil de décision servi : 0.3182

Machine : VM Ubuntu 24.04 (VirtualBox, 4 vCPU, 10 Go de RAM) sur un PC Windows 10. Le cluster kind
du Lab 0 (3 nœuds) **et** Locust tournent dans la même VM : les 4 vCPU sont partagés entre le
service, Knative, Kourier, l'activator et le générateur de charge. Kubeflow était en pause et
Airflow arrêté pendant le lab. Toutes les commandes et leurs sorties sont dans
`reports/m5/steps.log`.

## 1. Résumé

L'image FastAPI + ONNX Runtime du Lab 4 (`localhost:5001/scoring-api`) est servie par KServe
v0.21.0 en mode **Knative** : InferenceService `scoring-model` dans le namespace `scoring`,
joignable sur la passerelle Kourier `http://localhost:30080` avec l'en-tête
`Host: scoring-model-predictor.scoring.example.com`. L'autoscaler KPA vise 200 requêtes/s par pod
(`scaleMetric: rps`), de 0 à 5 pods. La version **2.0.0** (route `/version` en plus, même modèle
v9) a été déployée en canary 90/10, puis promue à 100 % : c'est elle qui est en production à la
fin du lab ; la révision 1.0.0 reste disponible pour un retour arrière.

Vérifications de l'étape 4 : `/health` → `{"status":"ok","model_loaded":true}` ; `/predict` sur
deux vraies lignes de test → probabilités 0.5091 (décision 1) et 0.2660 (décision 0), exactement
les valeurs du conteneur Docker du Lab 4 ; champion MLflow = version 9 avec
`decision_threshold` = 0.3182, et `/metadata` renvoie `"threshold": 0.3182`, `"model_version": "9"` :
le service décide comme l'évaluation du champion. L'appel interne depuis un pod
(`http://scoring-model-predictor.scoring/health`) répond aussi.

## 2. Benchmark de latence

Sortie de `uv run python serving/locust_report.py` (requêtes `/predict` seulement ; 100 users
pendant 2 min, 500 et 1000 users pendant 3 min) :

| Run | Requêtes | RPS | P50 (ms) | P95 (ms) | P99 (ms) | Erreurs (%) |
|---|---|---|---|---|---|---|
| run_100 | 36859 | 312.1 | 78 | 310 | 480 | 0.03 |
| run_500 | 59630 | 337.1 | 1200 | 2000 | 2700 | 0.01 |
| run_1000 | 55702 | 310.3 | 2800 | 4300 | 13000 | 0.06 |

Point de saturation : **dès le run 100**. 100 utilisateurs devraient envoyer ≈ 450 requêtes/s,
le service n'en sert que 312. Le débit ne monte plus ensuite (337 puis 310 requêtes/s) alors que
le nombre d'utilisateurs est multiplié par 5 puis par 10 : les requêtes font la queue, la latence
médiane passe de 78 ms à 1,2 s puis 2,8 s, et le P99 explose au run 1000 (13 s). **RPS max ≈ 340
requêtes/s.** C'est nettement moins que les 800 à 1 000 requêtes/s annoncés pour un poste
8 cœurs, ce qui est normal ici : la loi de Little donne, au run 1000,
latence ≈ 1000 / 310 − 0,2 s ≈ 3 s, ce que l'on mesure (P50 2,8 s).

Ce qui limite : **ni le modèle ni le nombre de pods, mais le CPU de la VM**. Pendant les runs, la
charge moyenne de la VM monte à 18 pour 4 vCPU, alors que chaque pod n'utilise que ≈ 300 m de CPU
sur la limite de 1 CPU. Locust, Kourier, l'activator, les `queue-proxy` et les pods se partagent
les 4 vCPU. L'inférence ONNX coûte 0,08 ms (Lab 4) : le coût est dans HTTP, JSON, Python et les
proxys. Les erreurs sont toutes des `502 Bad Gateway` (10, 8 et 31 requêtes), au moment où un pod
devient « non prêt » sous la charge.

## 3. Scale-up observé

Échantillonnage toutes les 5 s pendant les runs (`reports/m5/scaling_samples.log` : pods voulus
par le KPA, pods prêts, `kubectl top`) :

| Run | Pods (max observé) | CPU moyen par pod | Temps pour atteindre ce nombre de pods |
|---|---|---|---|
| run_100 | 3 (départ : 1) | ≈ 356 m | ≈ 11 s pour la décision (3 pods voulus), ≈ 60 s pour 3 pods prêts |
| run_500 | 3 (déjà là au départ) | ≈ 325 m | 0 s (pods encore chauds après le run 100) |
| run_1000 | 4 | ≈ 270 m | ≈ 12 s |

L'autoscaler n'atteint jamais `maxReplicas` (5) : il calcule le nombre de pods à partir du débit
**servi** (≈ 310-340 requêtes/s, soit 340 / 140 ≈ 3 pods), et ce débit est plafonné par le CPU de la
VM. Sous forte charge, les pods passent par moments « non prêts » (la sonde `/health` attend
derrière la file d'uvicorn) : Knative fait alors passer le trafic par l'activator (mode
« Proxy » du ServerlessService).

Scale-to-zero : **0 pod 121 s après le dernier appel** (fenêtre 60 s + délai de réduction 30 s +
délai de grâce). Démarrage à froid : **5,07 s** pour le premier appel, puis 0,013 s pour le
suivant.

## 4. Analyse canary

- Canary 90/10 (`canaryTrafficPercent: 10`, image 2.0.0) : `PREV 90`, `LATEST 10`, révision
  précédente `scoring-model-predictor-00007` (1.0.0), nouvelle `scoring-model-predictor-00008`
  (2.0.0).
- Répartition observée sur 200 requêtes `/metadata` : **183 × 1.0.0 / 17 × 2.0.0** (8,5 %).
- Cohérence : on attend 20 ± 4,2 (écart-type d'une loi binomiale n = 200, p = 0,1). 17 est à
  moins d'un écart-type de 20, dans la plage normale de 12 à 28 : le split est cohérent avec 90/10.
  Les adresses dédiées répondent bien : `latest-…/version` → `{"version":"2.0.0","model_version":"9"}`,
  `prev-…/metadata` → `"api_version":"1.0.0"`.
- Décision : **promotion**. La v2 renvoie exactement les mêmes probabilités et décisions que la v1
  sur la même requête (0.5091 → 1 ; 0.2660 → 0 ; même seuil 0.3182) et aucune erreur n'a été vue.
  Après `canaryTrafficPercent: 100` : `LATEST 100`, et 50 requêtes sur 50 servies par la 2.0.0.

## 5. Points d'amélioration

- **Séparer le générateur de charge du cluster** (Locust sur une autre machine, ou
  `--processes 4`) : on mesurerait le service et non la VM. Preuve : le RPS max augmente et le
  CPU par pod se rapproche de sa limite.
- **Plusieurs workers uvicorn par pod** (ou `containerConcurrency` réglé à la capacité réelle d'un
  pod) : la sonde `/health` ne resterait plus bloquée derrière la file, les pods resteraient
  « prêts » et les 502 disparaîtraient. Preuve : 0 erreur et un P99 plus bas au run 1000.
- **`minReplicas: 3` aux heures ouvrées** : voir `reports/mission-m5.md`, c'est le meilleur essai
  sur le P95 (−12,5 %) et le P99 (−31 %), au prix de 3 pods toujours allumés (≈ 0,6 CPU demandé,
  768 Mi de mémoire) et sans démarrage à froid.

## 6. (Optionnel) Comparatif des serveurs et bonus batch

Comparatif Triton / BentoML **non fait** : l'image Triton pèse ≈ 15 Go sur disque et la VM n'avait
plus que 11 à 13 Go libres (le disque de la VM a déjà été rempli une fois). Les fichiers de
l'étape 8 (`serving/prepare_triton.py`, `serving/v2_client.py`, manifests Triton et BentoML) sont
dans le repo mais n'ont pas été lancés.

| Serveur | Protocole | P50 (ms) | P95 (ms) | P99 (ms) | Image | Mémoire du pod |
|---|---|---|---|---|---|---|
| FastAPI + ONNX Runtime (`scoring-model`) | V1 `/predict` | 78 (run_100) | 310 | 480 | 535 Mo (125 Mo `.Size`) | limite 512 Mi |
| BentoML + scikit-learn (`scoring-bento`) | V1 `/predict` | non mesuré | non mesuré | non mesuré | 1,44 Go | — |
| Triton + ONNX Runtime (`scoring-triton`) | V2 | non mesuré | non mesuré | non mesuré | ≈ 15 Go | — |

Bonus batch (`BATCH_SIZE=50`, 20 users, 1 min) : 31,9 requêtes/s × 50 = **≈ 1 600 prédictions/s**
(contre 312 en unitaire au run 100, soit ≈ 5 fois plus), avec un P50 de 13 ms et 0 erreur.
Regrouper les demandes divise le coût par prédiction : le coût fixe (HTTP, JSON, proxys) est payé
une fois pour 50 demandes.
