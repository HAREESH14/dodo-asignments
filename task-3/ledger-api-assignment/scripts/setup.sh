#!/usr/bin/env bash
# ╔══════════════════════════════════════════════════════════════════════════════╗
# ║  Istio Installation & Mesh Setup                                            ║
# ║  Installs Istio, labels namespace for sidecar injection, deploys workloads  ║
# ╚══════════════════════════════════════════════════════════════════════════════╝
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TASK_DIR="$(dirname "$SCRIPT_DIR")"
KUBECONFIG_PATH="${KUBECONFIG:-$HOME/.kube/config}"

echo "═══════════════════════════════════════════════════════════"
echo "  Task 3: Installing Istio Service Mesh"
echo "═══════════════════════════════════════════════════════════"

# ── Step 1: Install istioctl if not present ──
if ! command -v istioctl &>/dev/null; then
  echo "[1/7] Installing istioctl..."
  curl -L https://istio.io/downloadIstio | ISTIO_VERSION=1.23.0 sh -
  export PATH="$PWD/istio-1.23.0/bin:$PATH"
else
  echo "[1/7] istioctl already installed: $(istioctl version --short 2>/dev/null || echo 'unknown')"
fi

# ── Step 2: Install Istio with demo profile (includes Ingress Gateway) ──
echo "[2/7] Installing Istio (demo profile)..."
istioctl install --set profile=demo -y

# Wait for Istio control plane
echo "     Waiting for istiod to be ready..."
kubectl rollout status deployment/istiod -n istio-system --timeout=120s

echo "     Waiting for istio-ingressgateway to be ready..."
kubectl rollout status deployment/istio-ingressgateway -n istio-system --timeout=120s

# ── Step 3: Create namespace with sidecar injection ──
echo "[3/7] Creating payments namespace with Istio sidecar injection..."
kubectl apply -f "$TASK_DIR/deploy/namespace.yaml"

# ── Step 4: Deploy service accounts ──
echo "[4/7] Deploying service accounts..."
kubectl apply -f "$TASK_DIR/deploy/serviceaccounts.yaml"

# ── Step 5: Deploy workloads (ledger-api + reporting + configmap) ──
echo "[5/7] Deploying workloads..."
kubectl apply -f "$TASK_DIR/deploy/configmap.yaml"
kubectl apply -f "$TASK_DIR/deploy/deployment.yaml"
kubectl apply -f "$TASK_DIR/deploy/service.yaml"
kubectl apply -f "$TASK_DIR/deploy/neighbour.yaml"
kubectl apply -f "$TASK_DIR/deploy/reporting-service.yaml"

# Wait for pods to be ready
echo "     Waiting for ledger-api pods..."
kubectl rollout status deployment/ledger-api -n payments --timeout=120s
echo "     Waiting for reporting pods..."
kubectl rollout status deployment/reporting -n payments --timeout=120s

# ── Step 6: Apply Istio security policies ──
echo "[6/7] Applying Istio security policies..."
# mTLS STRICT
kubectl apply -f "$TASK_DIR/istio/peer-authentication.yaml"
# Default-deny + identity-based authorization
kubectl apply -f "$TASK_DIR/istio/authorization-policies.yaml"
# Ingress Gateway + routing
kubectl apply -f "$TASK_DIR/istio/gateway.yaml"
kubectl apply -f "$TASK_DIR/istio/virtual-service.yaml"
kubectl apply -f "$TASK_DIR/istio/destination-rule.yaml"

# ── Step 7: Apply Kubernetes NetworkPolicies ──
echo "[7/7] Applying Kubernetes NetworkPolicies..."
kubectl apply -f "$TASK_DIR/network-policies/default-deny.yaml"
kubectl apply -f "$TASK_DIR/network-policies/allow-rules.yaml"

echo ""
echo "═══════════════════════════════════════════════════════════"
echo "  ✅ Istio mesh setup complete!"
echo "═══════════════════════════════════════════════════════════"
echo ""
echo "  Verify with:"
echo "    istioctl analyze -n payments"
echo "    kubectl get pods -n payments"
echo "    kubectl get peerauthentication -A"
echo "    kubectl get authorizationpolicy -n payments"
echo "    kubectl get networkpolicy -n payments"
