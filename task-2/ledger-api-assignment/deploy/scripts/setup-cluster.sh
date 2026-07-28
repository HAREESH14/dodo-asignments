#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
DEPLOY_DIR="$(cd -- "${SCRIPT_DIR}/.." && pwd)"
CLUSTER_NAME="dodo-payments"

for command in docker kind kubectl; do
  command -v "${command}" >/dev/null || { echo "Missing required command: ${command}" >&2; exit 1; }
done

if ! kind get clusters | grep -qx "${CLUSTER_NAME}"; then
  kind create cluster --name "${CLUSTER_NAME}" --config "${DEPLOY_DIR}/kind-config.yaml"
fi

kubectl cluster-info --context "kind-${CLUSTER_NAME}"

# Install admission controllers before workloads so the first deployment is
# policy-evaluated. Review these pinned controller releases periodically.
kubectl apply -f https://github.com/bitnami-labs/sealed-secrets/releases/download/v0.27.3/controller.yaml
kubectl -n kube-system rollout status deployment/sealed-secrets-controller --timeout=180s

# this below command give the issue for  limit annotaion so i added --server-side too ...
# kubectl apply -f https://github.com/kyverno/kyverno/releases/download/v1.12.5/install.yaml
kubectl apply --server-side  --force-conflicts -f https://github.com/kyverno/kyverno/releases/download/v1.12.5/install.yaml
kubectl -n kyverno rollout status deployment/kyverno-admission-controller --timeout=240s

kubectl apply -f https://raw.githubusercontent.com/kubernetes/ingress-nginx/controller-v1.11.1/deploy/static/provider/kind/deploy.yaml
kubectl -n ingress-nginx rollout status deployment/ingress-nginx-controller --timeout=240s

echo "Cluster prerequisites are ready. Run ./scripts/demo.sh to build and deploy the local overlay."
