#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
DEPLOY_DIR="$(cd -- "${SCRIPT_DIR}/.." && pwd)"
PROJECT_DIR="$(cd -- "${DEPLOY_DIR}/.." && pwd)"
CLUSTER_NAME="dodo-payments"

for command in docker kind kubectl; do
  command -v "${command}" >/dev/null || { echo "Missing required command: ${command}" >&2; exit 1; }
done

kind get clusters | grep -qx "${CLUSTER_NAME}" || {
  echo "Cluster ${CLUSTER_NAME} is not available. Run ./scripts/setup-cluster.sh first." >&2
  exit 1
}

docker build --pull --tag ledger-api:task1 "${PROJECT_DIR}/app"
kind load docker-image --name "${CLUSTER_NAME}" ledger-api:task1

kubectl apply -k "${PROJECT_DIR}/local-demo"
kubectl -n payments rollout status deployment/ledger-api --timeout=180s
kubectl -n payments rollout status deployment/reporting --timeout=120s

echo
echo "=== Hardened workload evidence ==="
kubectl get pods -n payments -o wide
kubectl get pod -n payments -l app.kubernetes.io/name=ledger-api \
  -o jsonpath='{.items[0].spec.containers[0].securityContext}'
echo

echo "=== Expected Kyverno rejection ==="
if kubectl apply --dry-run=server -f "${DEPLOY_DIR}/evidence/insecure-latest-image.yaml"; then
  echo "ERROR: insecure latest-tag image was accepted; inspect Kyverno status." >&2
  exit 1
else
  echo "PASS: Kyverno rejected nginx:latest as expected."
fi

echo
echo "Demo complete. Capture the two sections above as pods-running.png and policy-reject-insecure.png."
