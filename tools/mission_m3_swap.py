"""Mission Lab 3 — fabrique un export « réaliste mais faux » : deux colonnes numériques
inversées par le fournisseur (ici age <-> duration, voir dataset.yaml).

Chaque valeur reste plausible (un âge de 24 « ans » ou une durée de 45 « mois » existent),
donc les bornes larges du contrat ne voient rien ; mais tout le fichier est faux.

Usage (racine du repo) :
    python tools/mission_m3_swap.py data/raw/dataset.csv /tmp/swapped.csv [col_a col_b]
"""

import sys

import pandas as pd

src, dst = sys.argv[1], sys.argv[2]
a, b = (sys.argv[3], sys.argv[4]) if len(sys.argv) > 4 else ("age", "duration")
df = pd.read_csv(src)
df[[a, b]] = df[[b, a]].to_numpy()  # le fournisseur a inversé les deux colonnes
df.to_csv(dst, index=False)
print(f"{dst} : {len(df)} lignes, colonnes {a} et {b} inversées")
print(df[[a, b]].describe().loc[["mean", "min", "max"]].round(1).to_string())
