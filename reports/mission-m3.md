# Mission autonome — Lab 3 : un défaut que le contrat laisse passer

Binôme : Minyar Lajili (travail seul) · Dataset : `german-credit`

## 1. Le problème

Un fournisseur livre un export où **deux colonnes numériques sont inversées** : `age` contient
les durées de crédit et `duration` les âges. Chaque valeur prise seule reste plausible, donc la
suite Great Expectations (67 expectations, bornes larges de 0 à « 2 × l'étendue ») accepte le
fichier, avec un code de retour 0. Pourtant tout le lot est faux : il y a même des « demandeurs »
de 4 ans, et le modèle scorerait 1000 demandes avec des features absurdes.

## 2. La démarche

1. **Chercher ce que les règles ne voient pas.** Le contrat vérifie chaque valeur une par une
   (présence, type, bornes, modalités connues), mais jamais la forme d'une colonne entière. Une
   erreur qui garde chaque valeur dans les bornes passe donc forcément.
2. **Essais de défauts réalistes :**
   - durée exportée en **semaines** au lieu de mois (× 4,33) : déjà refusée, car beaucoup de
     valeurs dépassent la borne haute de `duration` (140). Mesuré avec la suite d'origine :
     maximum 312, 17,3 % des lignes au-dessus de 140, code de retour 1
     (`expect_column_values_to_be_between(duration)`) ;
   - **colonnes `age` et `duration` inversées** (erreur classique d'export ou de mapping) :
     `age` va de 4 à 72 et `duration` de 19 à 75. Tout reste entre 0 et 131 ou 140 : **accepté**.
     C'est le défaut retenu. Script : `tools/mission_m3_swap.py`.
3. **Choix du contrôle.** Resserrer les bornes min/max casserait des données propres (un client
   de 19 ans ou un crédit de 4 mois sont normaux). J'ai plutôt ajouté une expectation **par
   colonne numérique sur la moyenne** (`ExpectColumnMeanToBeBetween`), entre
   moyenne d'entraînement / 1,5 et moyenne d'entraînement × 1,5 (`MEAN_FACTOR` dans
   `src/validate_data.py`). Elle est générée depuis `dataset.yaml` et `train.csv` comme le reste
   de la suite : aucune colonne en dur.
4. **Choix du facteur 1,5.** Il ne faut pas bloquer le scénario de drift de `params.yaml`
   (`credit_amount` × 1,4, `duration` × 1,3, `age` − 8 ans) : c'est une évolution naturelle de la
   clientèle, que `detect_drift` doit signaler sans bloquer. Avec 1,5, le drift passe et
   l'inversion est refusée.

## 3. La preuve

Fichier défectueux :

```text
$ uv run python tools/mission_m3_swap.py data/raw/dataset.csv /tmp/swapped.csv
/tmp/swapped.csv : 1000 lignes, colonnes age et duration inversées
       age  duration
mean  20.9      35.5
min    4.0      19.0
max   72.0      75.0
```

**Avant** (suite d'origine, 67 expectations) :

```text
$ uv run python -m src.validate_data data/raw/dataset.csv      # fichier propre
code retour : 0   {'success': True, 'n_checks': 67, 'n_failed': 0, 'rows': 1000}
$ uv run python -m src.validate_data /tmp/swapped.csv          # colonnes inversées
code retour : 0   {'success': True, 'n_checks': 67, 'n_failed': 0, 'rows': 1000}   <- accepté !
```

**Après** (`python -m src.validate_data --build-suite` → 74 expectations, 7 de plus) :

```text
$ uv run python -m src.validate_data data/raw/dataset.csv      # fichier propre
code retour : 0   {'success': True, 'n_checks': 74, 'n_failed': 0}
$ uv run python -m src.validate_data /tmp/swapped.csv          # colonnes inversées
code retour : 1   {'success': False, 'n_checks': 74, 'n_failed': 2}
  failed : expect_column_mean_to_be_between(duration), expect_column_mean_to_be_between(age)
$ uv run python -m src.validate_data /tmp/corrupt.csv          # bugs de src/simulate.py corrupt
code retour : 1   {'success': False, 'n_checks': 74, 'n_failed': 4}
$ uv run python -m src.validate_data /tmp/drift.csv            # scénario de drift de params.yaml
code retour : 0   {'success': True, 'n_checks': 74, 'n_failed': 0}
```

Bornes générées : `duration` moyenne attendue entre 13,85 et 31,16 (observée 35,5 dans le fichier
inversé) ; `age` entre 23,55 et 52,99 (observée 20,9).

`make check-m3` après le changement : **20/20 vérifications OK** (dont « Suite GX verte sur les
données courantes » et « Gate GX : les données corrompues sont refusées »).

## 4. Les limites

- Une inversion entre deux colonnes **de même moyenne** (par exemple `installment_commitment` et
  `residence_since`, toutes deux entre 1 et 4) passerait encore. Il faudrait comparer la
  distribution entière (quantiles, test KS), ce qui revient à la détection de drift.
- Le contrôle porte sur le **lot entier**. Quelques lignes inversées au milieu d'un fichier
  propre ne déplacent presque pas la moyenne et passeraient.
- Le facteur 1,5 est un compromis : un vrai drift encore plus fort (montants × 1,6) serait bloqué
  comme une erreur. Il faudra peut-être le régler par colonne si la clientèle change beaucoup.
- L'image du pipeline KFP (`scoring-pipeline:1.2.0`) contient l'ancienne suite : il faut
  reconstruire l'image pour que le gate du pipeline applique aussi la nouvelle règle.
