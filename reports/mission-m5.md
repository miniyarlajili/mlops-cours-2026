# Mission autonome — Lab 5 : tenir la charge mieux, sans changer de machine

Binôme : Minyar Lajili (travail seul) · Dataset : `german-credit`

## 1. Le problème

Au run le plus chargé (1000 utilisateurs), le débit plafonne à ≈ 310 requêtes/s, le P95 atteint
4 s et le P99 13 à 16 s, avec quelques `502 Bad Gateway`. Pendant ce temps, chaque pod n'utilise
que ≈ 300 m de CPU sur sa limite d'1 CPU, alors que la VM (4 vCPU) est à une charge moyenne de 18.
Le ServerlessService de Knative reste en mode **Proxy** pendant tout le run : toutes les requêtes
passent par l'activator, et les pods passent régulièrement « non prêts ».

**Hypothèse de départ** : on ne manque pas de pods mais de CPU, et une partie de ce CPU part dans
les proxys (Kourier → activator → queue-proxy → uvicorn). Les pods démarrent aussi à zéro
(`minReplicas: 0`) et montent pendant que la charge arrive, ce qui crée une file au démarrage.

## 2. La démarche

Mêmes conditions pour chaque essai (script `~/mission.sh`, fichiers `serving/mission/*.yaml`) :
appliquer le manifest, attendre `Ready`, laisser 150 s de repos à l'autoscaler, puis **la même
charge** que le run 1000 (1000 users, spawn-rate 100, 3 min), en échantillonnant toutes les 5 s
le mode du ServerlessService (Proxy / Serve) et le nombre de pods. Un seul paramètre change par
essai par rapport à son point de départ.

| Essai | Changement (un seul) | Point de départ | Idée |
|---|---|---|---|
| 0 | aucun (`serving/scoring-isvc-v1-autoscale.yaml`) | — | mesure « avant » refaite dans les mêmes conditions |
| 1 | `autoscaling.knative.dev/target-burst-capacity: "0"` | essai 0 | sortir l'activator du chemin (un proxy de moins) |
| 2 | `containerConcurrency: 25` | essai 0 | limiter la file dans chaque pod pour que `/health` réponde |
| 3 | `minReplicas: 3` | essai 0 | partir avec 3 pods chauds au lieu de 0 |
| 4 | `target-burst-capacity: "0"` | essai 3 | l'essai 1 avec des pods déjà chauds |

Ce qui n'a pas marché :
- **Essai 1** : le P50 baisse (1,5 s) mais le P95 triple (12 s). Sans l'activator, les requêtes
  arrivent directement sur le premier pod démarré (on part de 0 pod) et s'y entassent : plus
  personne n'équilibre la charge entre pods.
- **Essai 2** : 11 % d'erreurs `503`. Avec 1000 utilisateurs et au plus 25 requêtes par pod, les
  files de l'activator débordent : la limite rejette des requêtes au lieu de les étaler.

## 3. La preuve

Sortie de `uv run python serving/locust_report.py "reports/m5/mission/*"` (CSV dans
`reports/m5/mission/`) :

| Run | Requêtes | RPS | P50 (ms) | P95 (ms) | P99 (ms) | Erreurs (%) |
|---|---|---|---|---|---|---|
| essai0-reference | 55603 | 309.2 | 2700 | 4000 | 16000 | 0.03 |
| essai1-tbc0 | 56990 | 318.1 | 1500 | 12000 | 21000 | 0.07 |
| essai2-concurrency25 | 59738 | 338.1 | 2500 | 7200 | 11000 | 11.18 |
| essai3-min3 | 60295 | 336.2 | 2700 | 3500 | 11000 | 0.02 |
| essai4-min3-tbc0 | 62782 | 350.8 | 1600 | 10000 | 22000 | 0.00 |

Mode du ServerlessService pendant le run (échantillons toutes les 5 s) : essai 0 → Proxy 66/66 ;
essai 1 → Proxy 67, Serve 32 ; essai 3 → Proxy 165, Serve 5 ; essai 4 → Proxy 170, Serve 34
(le comptage inclut les anciennes révisions, toujours en Proxy).

Résultat par rapport à l'essai 0 (« avant »), à charge égale :

- **Essai 3, `minReplicas: 3`** (le changement retenu) : P95 4000 → 3500 ms (**−12,5 %**), P99
  16000 → 11000 ms (−31 %), débit +9 % (309 → 336 requêtes/s), erreurs 14 → 14 requêtes
  (0,025 % → 0,023 %, inchangé).
- **Essai 4** : taux d'erreur 0,03 % → **0 %** (0 erreur sur 62 782 requêtes, **−100 %**) et débit
  +13 %, mais P95 ×2,5 (10 s).

**L'objectif de −25 % sur le P95 n'est pas atteint.** Il n'est atteint que sur le taux d'erreur
(essai 4), au prix d'une latence de queue bien pire, donc ce n'est pas un vrai gain. Je recommande
l'essai 3.

Pourquoi le P95 bouge si peu : tant que le CPU de la VM plafonne le débit à ≈ 340 requêtes/s, la
loi de Little fixe la latence moyenne (1000 users / 340 requêtes/s − 0,2 s d'attente ≈ 2,7 s, le
P50 mesuré). Une configuration de l'InferenceService peut seulement mieux répartir l'attente (P99,
erreurs), pas la supprimer.

## 4. Les limites

- Un seul run de 3 min par essai : l'écart entre deux mesures de la même configuration (run_1000 :
  P95 4300 ms ; essai 0 : 4000 ms) est de ≈ 7 %. Les 12,5 % de l'essai 3 sont donc un gain réel
  mais modeste, et les erreurs (14 requêtes) sont trop rares pour conclure sur elles seules.
- Coût de `minReplicas: 3` : trois pods toujours allumés (600 m de CPU et 768 Mi de mémoire
  réservés), plus de scale-to-zero, donc plus d'économie la nuit. En échange, plus de démarrage à
  froid (5 s mesurées à l'étape 5).
- Le vrai goulot (Locust et le cluster sur les mêmes 4 vCPU, un seul worker uvicorn par pod) ne se
  règle pas par la configuration de l'InferenceService : il faudrait un générateur de charge sur
  une autre machine, ou plusieurs workers dans l'image (changement de code, hors mission).
- La configuration retenue n'est pas laissée en place : l'ISVC final est celui du canary promu
  (`minReplicas: 1`), pour que `make check-m5` corresponde à l'énoncé.
