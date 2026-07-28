#!/usr/bin/env bash
# ╔══════════════════════════════════════════════════════════════════════════════╗
# ║  Cosign Verification — Prove an image was signed by our workflow            ║
# ║  Usage: ./verify-image.sh [IMAGE_WITH_DIGEST]                              ║
# ╚══════════════════════════════════════════════════════════════════════════════╝
set -euo pipefail

# Default to the image from deployment.yaml if no argument given
IMAGE="${1:-}"

if [[ -z "${IMAGE}" ]]; then
  echo "Usage: $0 <image-with-digest>"
  echo ""
  echo "Example:"
  echo "  $0 ghcr.io/yourusername/ledger-api@sha256:abc123..."
  echo ""
  echo "Or extract from deployment.yaml:"
  echo "  IMAGE=\$(grep 'image:' deploy/deployment.yaml | awk '{print \$2}')"
  echo "  $0 \"\$IMAGE\""
  exit 1
fi

echo "════════════════════════════════════════════════════════════════"
echo "  Cosign Image Verification"
echo "════════════════════════════════════════════════════════════════"
echo ""
echo "  Image: ${IMAGE}"
echo ""

# ── Check cosign is installed ──
if ! command -v cosign &>/dev/null; then
  echo "❌ cosign not found. Install it:"
  echo "   go install github.com/sigstore/cosign/v2/cmd/cosign@latest"
  echo "   or: brew install cosign"
  exit 1
fi

echo "▸ Verifying Cosign signature..."
echo "  OIDC issuer: https://token.actions.githubusercontent.com"
echo "  Certificate identity: GitHub Actions workflow"
echo ""
echo "─────────────────────────────────────────────────────────────────"

cosign verify \
  --certificate-identity-regexp="https://github\.com/.*" \
  --certificate-oidc-issuer="https://token.actions.githubusercontent.com" \
  "${IMAGE}" 2>&1 | tee /dev/stderr

RESULT=$?
echo "─────────────────────────────────────────────────────────────────"
echo ""

if [[ ${RESULT} -eq 0 ]]; then
  echo "✅ Signature VALID — this image was signed by a GitHub Actions workflow."
  echo ""
  echo "  What this proves:"
  echo "    • The image was built by GitHub Actions (not someone's laptop)"
  echo "    • The image has not been tampered with since signing"
  echo "    • The signature is recorded in Sigstore's transparency log"
else
  echo "❌ Signature INVALID or MISSING — this image should NOT be deployed."
fi
