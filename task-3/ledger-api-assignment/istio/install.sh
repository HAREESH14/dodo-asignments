#!/usr/bin/env bash
# ╔══════════════════════════════════════════════════════════════════════════════╗
# ║  Istio Installation Helper                                                   ║
# ║  Downloads and installs Istio with the demo profile on a kind cluster       ║
# ╚══════════════════════════════════════════════════════════════════════════════╝
set -euo pipefail

ISTIO_VERSION="${ISTIO_VERSION:-1.23.0}"

echo "═══════════════════════════════════════════════════════════"
echo "  Installing Istio ${ISTIO_VERSION}"
echo "═══════════════════════════════════════════════════════════"

# Download istioctl
if ! command -v istioctl &>/dev/null; then
  echo "Downloading Istio ${ISTIO_VERSION}..."
  curl -L https://istio.io/downloadIstio | ISTIO_VERSION=${ISTIO_VERSION} sh -
  export PATH="$PWD/istio-${ISTIO_VERSION}/bin:$PATH"
  echo "istioctl installed: $(istioctl version --client 2>/dev/null)"
else
  echo "istioctl already installed: $(istioctl version --short 2>/dev/null || echo 'present')"
fi

# Install with demo profile (includes ingress/egress gateways)
echo ""
echo "Installing Istio with demo profile..."
istioctl install --set profile=demo -y

# Verify
echo ""
echo "Verifying installation..."
kubectl get pods -n istio-system
echo ""
istioctl verify-install

echo ""
echo "✅ Istio ${ISTIO_VERSION} installed successfully."
echo ""
echo "Next: Label your namespace for automatic sidecar injection:"
echo "  kubectl label namespace payments istio-injection=enabled"
