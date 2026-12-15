# Rapport comparatif — Kubeflow Pipelines vs Airflow (Lab 2)

**Binôme :** miniyarlajili · **Date :** 2026-12-09 · **Machine :** VM Ubuntu 24.04 (4 vCPU, 12 Go de RAM) dans VirtualBox, sur un PC Windows 10 (24 Go) · **Dataset :** german-credit

## 1. Contexte

Le pipeline de scoring du Lab 1 est découpé en 6 étapes : `ingest`, `validate`, `prepare`, `train`, `evaluate`, `register`. Il est écrit deux fois : une pipeline Kubeflow (KFP) et un DAG Airflow. Dans les deux cas, chaque étape tourne dans un pod du cluster kind `mlops-lab`, avec la même image `scoring-pipeline:1.0.0` et le même code `src/`. Seul l'orchestrateur change. Les modèles sont suivis dans MLflow et le modèle gagnant reçoit l'alias `champion`.

## 2. Résultats quantitatifs

| Mesure | KFP | Airflow |
|---|---|---|
| Installation de zéro (min) | non chronométrée | non chronométrée |
| Temps jusqu'au premier run réussi (min) | ~14,5 (premier run, 25/11) | non chronométré |
| Durée d'un run complet (min) | 4,0 (240 s) | 2,25 (135 s) |
| Relance avec les mêmes paramètres (min) | 3,5 (211 s, avec cache) | 1,45 (87 s, sans cache) |
| Hot-reload : modifier un step et voir le résultat (min) | non mesuré | non mesuré |
| Lignes de code propres à l'orchestrateur | 269 (components.py 181 + scoring_pipeline.py 88) | 71 (scoring_dag.py) |
| Mémoire consommée par l'outil (Go, `docker stats`) | non isolée (les 3 nœuds kind : 4,1 Go au total) | 1,9 |

## 3. Analyse qualitative

### Developer experience

Le DAG Airflow est trois à quatre fois plus court (71 lignes contre 269). Il appelle directement `pipelines/stage.py`. KFP demande plus de code : composants typés, compilation en YAML, envoi de la pipeline. En échange, les entrées et sorties sont typées et les artefacts passent d'un step à l'autre sans code supplémentaire. Avec Airflow, les fichiers passent par S3 et les petites valeurs par XCom.

### Scaling

Les deux outils lancent un pod par étape, donc ils montent en charge de la même façon sur Kubernetes. KFP gère en plus un cache par étape : à la relance, les étapes inchangées ne sont pas refaites. Chez nous, le gain est faible (211 s contre 240 s), car le temps est surtout passé à créer les pods, pas à calculer. Airflow n'a pas de cache.

### Debugging

Dans les deux cas, on lit les logs de chaque étape dans l'interface. KFP montre le lignage d'un artefact en un clic. Avec Airflow, il faut parcourir les logs et les dossiers S3.

## 4. Recommandation

Je choisirais KFP pour une équipe de data science qui travaille déjà sur Kubernetes et veut du cache, du lignage et des artefacts typés. Je choisirais Airflow pour des pipelines planifiés, nombreux et variés, où l'équipe connaît déjà Python et veut un DAG court à maintenir. Condition commune : avoir un cluster stable et de la mémoire (KFP seul ajoute de nombreux pods).

## 5. Limites de la comparaison

Les durées viennent d'une VM chargée dans VirtualBox, avec un disque qui a été abîmé et réparé pendant le lab. Elles ne sont donc pas représentatives d'un vrai cluster. Chaque durée est mesurée sur un ou deux runs seulement. Les temps d'installation, de premier pipeline et de hot-reload n'ont pas été chronométrés. Airflow tourne en Docker Compose (pas le KubernetesExecutor) et KFP n'a pas été testé sur un cluster géré comme GKE. Le jeu de données est petit : l'effet du cache et du parallélisme serait plus net sur des données plus lourdes.
