# Rapport — Lab 0 : setup de l'environnement

Binôme : Minyar Lajili (travail seul) · Dataset : `german-credit`

## 1. Objectif

Mettre en place une seule fois la stack utilisée dans tous les labs du cours : Docker, un cluster Kubernetes local (kind), un stockage objet S3 (SeaweedFS), un serveur MLflow, un environnement Python 3.12 isolé avec `uv` (MLflow + DVC), puis valider le tout avec `make check-m0`. Livrable : `make check-m0` validé à 100 % et une première pull request (branche `lab/m0-setup`) fusionnée.

## 2. Ce qui a été mis en place

- **Machine virtuelle** : VM Ubuntu 24.04 créée par Vagrant dans VirtualBox (sur un PC Windows 10), 4 vCPU et 8 à 12 Go de RAM selon les labs. Ansible (playbook lancé par `vagrant up`) installe Docker, `kubectl`, `helm`, `k9s` et `kind`.
- **Fork du repo du cours** `mlops-cours-2026`, cloné en SSH, avec le repo du professeur en remote `upstream`.
- **Cluster kind `mlops-lab`** : 3 nœuds (1 control-plane + 2 workers), avec un registry d'images local sur `localhost:5001`.
- **SeaweedFS** (stockage S3 compatible AWS) dans le namespace `storage` : API S3 sur le port 8333, interface web (filer) sur `http://localhost:8888`.
- **MLflow** dans le namespace `mlflow`, joignable sur `http://localhost:5000` grâce à `make pf` (port-forwards). Les artefacts sont rangés dans le bucket S3 `mlflow-artifacts`.
- **Python 3.12** dans un environnement `uv`, avec MLflow et DVC.

## 3. Vérification

- **Test de fumée MLflow** (`labs/m0-setup/smoke_mlflow.py`) : il crée l'expérience `smoke-test`, logge un run `hello-mlops` avec un paramètre, deux métriques de test et un petit fichier texte (`hello.txt`). Le fichier passe par le serveur MLflow (mode proxy) jusqu'au bucket S3 : le client n'a besoin d'aucun identifiant S3.
- **`make check-m0`** : checklist entièrement verte (livrable du lab).
- **Pull request #1** (`lab/m0-setup`) fusionnée dans le fork.

## 4. Difficultés rencontrées

- **Disque C: presque plein** : l'image Ubuntu, la VM et les images Docker (environ 4 Go de téléchargements d'après l'énoncé) prennent beaucoup de place. Il a fallu libérer de l'espace.
- **VirtualBox lent** : la VM se mettait parfois en pause ou répondait lentement ; après un redémarrage, les port-forwards lancés trop tôt s'arrêtaient (« lost connection to pod »). J'ai ajouté dans `make pf` une attente que SeaweedFS et MLflow soient prêts (`kubectl rollout status`).
- **Chargement des images dans kind** : `kind load` échouait parfois (« content digest ... not found »). J'ai ajouté dans `make preload` un import direct de l'image dans chaque nœud (`docker save | ctr images import`).
- **Commandes bloquées dans `check.sh`** : ajout de `timeout -k 10` pour tuer une commande qui ignore l'arrêt normal.
- **Mémoire** : le cluster à 3 nœuds demande beaucoup de RAM ; la VM est passée de 8 Go (origine) à 12 Go pour les labs 2 à 4, puis à 10 Go pour le Lab 5 (au-delà, Windows manque de mémoire).

## 5. Ce que j'ai appris

- L'**Infrastructure as Code** : la VM (Vagrantfile), son installation (Ansible) et le cluster (manifests + Makefile) sont décrits dans des fichiers versionnés, donc reproductibles.
- La différence entre une VM (système complet) et un conteneur (partage le noyau, plus léger).
- Le vocabulaire Kubernetes de base : nœud, pod, deployment, service, namespace.
- Le rôle de chaque brique : S3 pour stocker les fichiers, MLflow pour suivre les expériences.
- La convention de travail du cours : une branche `lab/...` par lab et une pull request.
