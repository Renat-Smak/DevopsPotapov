#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"
name="lab11-$$"
tmp=$(mktemp -d)
export KUBECONFIG="$tmp/config"
cleanup() {
  if [[ -n ${pf:-} ]]; then kill "$pf" 2>/dev/null || true; fi
  kind delete cluster --name "$name"
  rm -f "$tmp/config" "$tmp/forward" "$tmp/drain" "$tmp/describe"
  rmdir "$tmp"
}
docker build -t counter:lab09 lab09
for v in 1.0.0 1.1.0; do
  docker build --build-arg VERSION="$v" -t pharmacy:"$v" .
done
kind create cluster --name "$name" --wait 120s
trap cleanup EXIT
kind load docker-image --name "$name" counter:lab09 pharmacy:1.0.0 pharmacy:1.1.0
pods() { kubectl get pods -l app=pharmacy; }
ready() {
  kubectl rollout status deployment/pharmacy --timeout=100s
  for i in {1..50}; do
    if [[ $(pods | awk '$3=="Running" && $2=="1/1"{n++} END{print n+0}') == "$1" && $(kubectl get pods -l app=pharmacy -o name | wc -l) -eq $1 ]]; then
      pods
      return
    fi
    sleep 1
  done
  pods
  return 1
}
forward() {
  kubectl port-forward service/pharmacy 18080:80 >"$tmp/forward" 2>&1 &
  pf=$!
  for i in {1..30}; do
    if grep -q 'Forwarding from' "$tmp/forward"; then break; fi
    sleep 1
  done
  cat "$tmp/forward"
  curl -fsSi http://127.0.0.1:18080/health
  kill "$pf"
  wait "$pf" || true
  pf=
}
echo '=== 1 ==='
kubectl get nodes
kubectl apply -f deployment.yaml
ready 2
echo '=== 2 ==='
kubectl apply -f service.yaml
kubectl get svc pharmacy
forward
echo '=== 3 ==='
for n in 4 2; do
  kubectl scale deployment/pharmacy --replicas="$n"
  ready "$n"
done
echo '=== 4 ==='
version() {
  ready 2
  kubectl get pods -l app=pharmacy -o custom-columns=NAME:.metadata.name,IMAGE:.spec.containers[0].image
  [[ $(kubectl get pods -l app=pharmacy -o jsonpath='{.items[*].spec.containers[0].image}') == "pharmacy:$1 pharmacy:$1" ]]
}
kubectl set image deployment/pharmacy pharmacy=pharmacy:1.1.0
version 1.1.0
kubectl rollout undo deployment/pharmacy
version 1.0.0
echo '=== 5 ==='
sed 's/pharmacy:1.0.0/pharmacy:missing-lab11/' deployment.yaml | kubectl apply -f -
for i in {1..90}; do
  bad=$(pods | awk '$3=="ImagePullBackOff"{print $1}')
  [[ -n "$bad" ]] && break
  sleep 2
done
pods
test -n "$bad"
kubectl describe pod "$bad" | tee "$tmp/describe"
grep -q 'missing-lab11' "$tmp/describe"
kubectl apply -f deployment.yaml
version 1.0.0
echo '=== 6 ==='
old=$(kubectl get pods -l app=pharmacy -o jsonpath='{.items[0].metadata.name}')
pods
kubectl delete pod "$old" --timeout=60s
ready 2
if kubectl get pod "$old" >/dev/null 2>&1; then exit 1; fi
echo '=== 7 ==='
kubectl apply -f pdb.yaml
kubectl wait pdb/pharmacy --for=jsonpath='{.status.disruptionsAllowed}'=1 --timeout=60s
kubectl get pdb
node=$(kubectl get nodes -o jsonpath='{.items[0].metadata.name}')
if kubectl drain "$node" --pod-selector=app=pharmacy --ignore-daemonsets --timeout=25s >"$tmp/drain" 2>&1; then
  echo 'Unexpected drain success'
  exit 1
fi
cat "$tmp/drain"
grep -qi 'disruption budget' "$tmp/drain"
kubectl get pdb
pods
[[ $(kubectl get pdb pharmacy -o jsonpath='{.status.currentHealthy}') == 1 ]]
[[ $(kubectl get pdb pharmacy -o jsonpath='{.status.disruptionsAllowed}') == 0 ]]
forward
kubectl uncordon "$node"
ready 2
kubectl get pdb
echo 'PASS: 1-7'
