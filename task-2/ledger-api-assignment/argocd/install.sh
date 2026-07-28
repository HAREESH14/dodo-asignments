#!/usr/bin/env bash
# ╔══════════════════════════════════════════════════════════════════════════════╗
# ║  ArgoCD — Local Installation & Configuration                               ║
# ║  Installs ArgoCD on the kind cluster and configures the payments app.       ║
# ╚══════════════════════════════════════════════════════════════════════════════╝
set -euo pipefail

ARGOCD_VERSION="v2.14.3"
ARGOCD_NAMESPACE="argocd"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ARGOCD_DIR="${SCRIPT_DIR}"

echo "════════════════════════════════════════════════════════════════"
echo "  ArgoCD Installation — Dodo Payments"
echo "════════════════════════════════════════════════════════════════"

# ── Step 1: Create argocd namespace ──
echo ""
echo "▸ Creating namespace: ${ARGOCD_NAMESPACE}"
kubectl create namespace "${ARGOCD_NAMESPACE}" --dry-run=client -o yaml | kubectl apply -f -

# ── Step 2: Install ArgoCD ──
echo "▸ Installing ArgoCD ${ARGOCD_VERSION}..."
kubectl apply -n "${ARGOCD_NAMESPACE}" \
  -f "https://raw.githubusercontent.com/argoproj/argo-cd/${ARGOCD_VERSION}/manifests/install.yaml"

# ── Step 3: Wait for ArgoCD server to be ready ──
echo "▸ Waiting for ArgoCD server to be ready..."
kubectl rollout status deployment/argocd-server -n "${ARGOCD_NAMESPACE}" --timeout=180s
kubectl rollout status deployment/argocd-repo-server -n "${ARGOCD_NAMESPACE}" --timeout=180s
kubectl rollout status deployment/argocd-applicationset-controller -n "${ARGOCD_NAMESPACE}" --timeout=180s

echo "▸ ArgoCD server is ready."

# ── Step 4: Get initial admin password ──
echo ""
echo "▸ ArgoCD initial admin password:"
ARGOCD_PASSWORD=$(kubectl -n "${ARGOCD_NAMESPACE}" get secret argocd-initial-admin-secret \
  -o jsonpath="{.data.password}" 2>/dev/null | base64 -d 2>/dev/null || echo "not-ready-yet")
echo "  Username: admin"
echo "  Password: ${ARGOCD_PASSWORD}"
echo ""

# ── Step 5: Apply ArgoCD Project and Application ──
echo "▸ Applying ArgoCD Project..."
kubectl apply -f "${ARGOCD_DIR}/project.yaml"

echo "▸ Applying ArgoCD Application..."
kubectl apply -f "${ARGOCD_DIR}/application.yaml"

# ── Step 6: Port-forward instructions ──
echo ""
echo "════════════════════════════════════════════════════════════════"
echo "  ✅ ArgoCD installed and configured!"
echo "════════════════════════════════════════════════════════════════"
echo ""
echo "  Access the ArgoCD UI:"
echo "    kubectl port-forward svc/argocd-server -n argocd 8443:443"
echo "    Open: https://localhost:8443"
echo "    Login: admin / ${ARGOCD_PASSWORD}"
echo ""
echo "  Check sync status:"
echo "    kubectl get applications -n argocd"
echo ""
echo "  Demo drift detection + self-heal:"
echo "    1. kubectl edit deployment ledger-api -n payments"
echo "       (change replicas to 99)"
echo "    2. Watch ArgoCD auto-revert:"
echo "       kubectl get applications -n argocd -w"
echo ""
