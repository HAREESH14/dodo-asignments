#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
DEPLOY_DIR="$(cd -- "${SCRIPT_DIR}/.." && pwd)"
OUTPUT="${DEPLOY_DIR}/secrets/sealed-secret.yaml"

command -v kubectl >/dev/null || { echo "kubectl is required" >&2; exit 1; }
command -v kubeseal >/dev/null || { echo "kubeseal is required; install it before continuing" >&2; exit 1; }

read -r -s -p "Stripe API key: " STRIPE_API_KEY
echo
read -r -s -p "Database password: " DB_PASSWORD
echo

umask 077
kubectl create secret generic ledger-api-secrets \
  --namespace payments \
  --from-literal=STRIPE_API_KEY="${STRIPE_API_KEY}" \
  --from-literal=DB_PASSWORD="${DB_PASSWORD}" \
  --dry-run=client -o yaml \
  | kubeseal --format yaml --namespace payments --name ledger-api-secrets > "${OUTPUT}"

unset STRIPE_API_KEY DB_PASSWORD
echo "Wrote encrypted SealedSecret to ${OUTPUT}. Verify it contains encryptedData only before committing."



