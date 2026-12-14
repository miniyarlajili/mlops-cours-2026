#!/usr/bin/env bash
# Mission Lab 5 : même charge (1000 users, spawn 100, 3 min), un paramètre à la fois.
cd ~/mlops-cours-2026
export PATH=$HOME/.local/bin:$PATH
mkdir -p serving/mission reports/m5/mission
export ISVC_HOST=$(kubectl get isvc scoring-model -n scoring -o jsonpath='{.status.url}' | cut -d/ -f3)
SEL=serving.kserve.io/inferenceservice=scoring-model
# Variante 1 : un seul changement, target-burst-capacity = 0 (activator hors du chemin)
sed 's#autoscaling.knative.dev/scale-down-delay: "30s"  \# attendre 30 s avant de réduire#&\n    autoscaling.knative.dev/target-burst-capacity: "0"  \# mission : activator hors du chemin des requêtes#' \
  serving/scoring-isvc-v1-autoscale.yaml > serving/mission/essai1-tbc0.yaml
trial() {  # $1 nom $2 manifest
  echo "=== $1 ($2) $(date +%T)"
  kubectl apply -f $2
  sleep 10; kubectl wait --for=condition=Ready isvc/scoring-model -n scoring --timeout=300s
  # point de départ identique : laisser l'autoscaler revenir au repos (1 pod)
  sleep 150
  kubectl get kpa,sks -n scoring
  ( while true; do echo "$(date +%s) $(kubectl get sks -n scoring --no-headers 2>/dev/null | awk '{printf "%s=%s ", $1, $2}') pods=$(kubectl get pods -n scoring -l $SEL --no-headers 2>/dev/null | grep -c Running)"; sleep 5; done ) > reports/m5/mission/$1_samples.log & S=$!
  uv run locust -f serving/locustfile.py --host http://localhost:30080 --users 1000 --spawn-rate 100 \
     --run-time 3m --headless --only-summary --csv=reports/m5/mission/$1 2>&1 | grep -E "Aggregated|POST" | tail -2
  kill $S
  awk '{for(i=2;i<=NF;i++) if($i ~ /00/) {split($i,a,"="); c[a[2]]++}} END{for(k in c) print "  mode", k, c[k]}' reports/m5/mission/$1_samples.log
}
for t in "$@"; do trial ${t%%:*} ${t#*:}; done
uv run python serving/locust_report.py "reports/m5/mission/*"
echo MISSION_DONE
