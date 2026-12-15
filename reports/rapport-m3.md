# Rapport — Lab 3 : validation des données et du modèle

Binôme : Minyar Lajili (travail seul) · Dataset : `german-credit`

## 1. Objectif

Ajouter au pipeline KFP `scoring-pipeline` des étapes de validation qui **bloquent** l'entraînement ou l'enregistrement si quelque chose ne va pas : contrat de données (Great Expectations), détection de drift, et validation du modèle (Evidently + tests comportementaux). Livrable : pipeline KFP avec gates bloquants + rapports HTML.

Pipeline : `ingest → validate_data → prepare → detect_drift → train → evaluate → validate_model → register`. Un gate en échec arrête le run.

## 2. Contrat de données (Great Expectations)

La suite `scoring_contract` (dossier `gx/`) contient **67 expectations**. Elle est **générée** par `python -m src.validate_data --build-suite` à partir de `dataset.yaml` et des données d'entraînement, puis versionnée dans Git :

- structure : colonnes attendues présentes, nombre de lignes minimal (2 expectations) ;
- pour chaque colonne : pas de valeur manquante et bon type (21 + 21) ;
- numériques : bornes larges, même signe et au plus deux fois l'étendue observée (7) ;
- catégorielles : seulement les modalités vues à l'entraînement, et cible : classes connues et part de « bad » plausible (16 au total).

Les contrôles de valeurs tolèrent 1 % d'écarts (`mostly` = 0.99). Sorties : `reports/validation.json`, `reports/validation.html` et Data Docs.

Après la mission autonome (`reports/mission-m3.md`), la suite compte **74 expectations** : 7 contrôles de plus, un par colonne numérique, sur la moyenne de la colonne (entre moyenne d'entraînement / 1,5 et × 1,5). Ils refusent un export où `age` et `duration` sont inversées, que les bornes larges acceptaient.

## 3. Gate bloquant

`src/simulate.py corrupt` fabrique trois bugs « silencieux » : la première variable numérique change d'unité (× 100), la première catégorielle reçoit un code `INCONNU` sur 10 % des lignes, la cible manque sur 5 % des lignes. Le pipeline de test `pipelines/test_bad_data.py` (`ingest → corrupt_data → validate_data → prepare_features`) **échoue** à `validate_data` comme prévu : l'étape `prepare_features` n'est jamais lancée.

## 4. Détection de drift

`src/detect_drift.py` compare train et test (ou référence et lot courant) colonne par colonne, cible comprise :

- significativité : test de Kolmogorov-Smirnov (numérique) ou χ² (catégorielle), `ks_alpha` = 0.05 ;
- magnitude : PSI sur les déciles de la référence, `psi_threshold` = 0.25 (plus la distance de Wasserstein pour les numériques) ;
- une colonne dérive si p-value < 0.05 **et** PSI ≥ 0.25 ; le lot dérive si au moins 10 % des colonnes dérivent (`drift_share` = 0.1).

Le scénario de démonstration (`pipelines/drift_demo.py`, `params.yaml`) simule une clientèle plus jeune qui emprunte plus et plus longtemps : `credit_amount` × 1.4, `duration` × 1.3, `age` − 8. Dans cette démo le drift est signalé sans bloquer. Rapports : `reports/drift.json`, `.md` et `.html` (Evidently).

## 5. Validation du modèle

`src/validate_model.py` lance :

1. **Evidently** (ClassificationPreset) sur le test, au seuil de décision du modèle : la métrique primaire doit atteindre `promotion_threshold` (0.70) et l'écart relatif de ROC AUC entre entraînement et test doit rester sous 20 % (sur-apprentissage).
2. **Tests comportementaux** (`tests/test_model_behavior.py`, réglés par `tests/behavior.yaml`) :
   - métrique primaire au seuil ;
   - coût métier inférieur aux politiques naïves ;
   - performance par sous-groupe sensible (âge, situation personnelle, travailleur étranger ; groupes d'au moins 30 demandes) ;
   - invariance : changer `residence_since` ne doit pas changer plus de 5 % des décisions ;
   - directionnel : `credit_amount` × 1.5 et `duration` × 1.5 ne doivent pas faire baisser le risque (tolérance 0.05, au plus 5 % de violations).

## 6. Résultat

`make check-m3` : **20/20**. Les valeurs détaillées des rapports (PSI par colonne, scores Evidently) ne sont pas recopiées ici : non mesurées dans ce rapport.

## 7. Difficultés et apprentissages

- Les seuils doivent être bien choisis : des bornes trop serrées bloqueraient des variations normales. Le contrat attrape les erreurs grossières (unité, code inconnu, trous), le drift s'occupe des variations naturelles.
- Un test statistique seul est trop sensible sur beaucoup de données : combiner p-value **et** PSI évite les fausses alertes.
- Tout est généré depuis `dataset.yaml`, `params.yaml` et `behavior.yaml` : changer de dataset ne demande pas de réécrire le pipeline.
- La VM chargée rendait les runs KFP lents (voir le rapport du Lab 2).
