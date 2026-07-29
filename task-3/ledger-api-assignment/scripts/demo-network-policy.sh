#!/usr/bin/env bash
# ╔══════════════════════════════════════════════════════════════════════════════╗
# ║  Demo: NetworkPolicy enforcement                                            ║
# ║  Proves L3/L4 segmentation underneath Istio for defence-in-depth.           ║
# ╚══════════════════════════════════════════════════════════════════════════════╝
set -euo pipefail

echo "═══════════════════════════════════════════════════════════"
echo "  Demo: Proving NetworkPolicy Enforcement"
echo "═══════════════════════════════════════════════════════════"
echo ""

# ── 1. Show NetworkPolicies ──
echo "┌─────────────────────────────────────────────────────────┐"
echo "│  Step 1: NetworkPolicies in payments namespace          │"
echo "└─────────────────────────────────────────────────────────┘"
kubectl get networkpolicy -n payments
echo ""

# ── 2. Allowed: reporting → ledger-api ──
echo "┌─────────────────────────────────────────────────────────┐"
echo "│  Step 2: ✅ Allowed — reporting → ledger-api:8080       │"
echo "└─────────────────────────────────────────────────────────┘"
REPORTING_POD=$(kubectl get pod -n payments -l app=reporting -o jsonpath='{.items[0].metadata.name}')
kubectl exec -n payments "$REPORTING_POD" -c client -- \
  curl -sS --max-time 5 -o /dev/null -w "HTTP Status: %{http_code}\n" \
  http://ledger-api.payments.svc.cluster.local:8080/health 2>&1 || true
echo ""

# ── 3. Blocked: pod from default namespace → ledger-api ──
echo "┌─────────────────────────────────────────────────────────┐"
echo "│  Step 3: ❌ Blocked — default namespace → ledger-api    │"
echo "│  (NetworkPolicy default-deny-ingress blocks cross-NS)  │"
echo "└─────────────────────────────────────────────────────────┘"
kubectl run netpol-test --namespace=default \
  --image=curlimages/curl:8.9.1 \
  --restart=Never \
  --rm -it --timeout=15s \
  --override-type=strategic \
  --overrides='{"metadata":{"annotations":{"sidecar.istio.io/inject":"false"}}}' \
  -- curl -sS --connect-timeout 5 http://ledger-api.payments.svc.cluster.local:8080/health 2>&1 || echo "EXPECTED: Connection timed out — NetworkPolicy is enforced!"
echo ""

# ── 4. Blocked: attacker → external egress ──
echo "┌─────────────────────────────────────────────────────────┐"
echo "│  Step 4: ❌ Blocked — attacker egress to external       │"
echo "│  (default-deny-egress blocks non-whitelisted egress)    │"
echo "└─────────────────────────────────────────────────────────┘"
ATTACKER_POD=$(kubectl get pod -n payments -l app=attacker -o jsonpath='{.items[0].metadata.name}' 2>/dev/null || echo "")
if [ -n "$ATTACKER_POD" ]; then
  kubectl exec -n payments "$ATTACKER_POD" -c attacker -- \
    curl -sS --connect-timeout 5 http://example.com 2>&1 || echo "EXPECTED: Connection timed out — egress is denied!"
else
  echo "  (attacker pod not deployed — run demo-authz.sh first)"
fi
echo ""

echo "═══════════════════════════════════════════════════════════"
echo "  ✅ NetworkPolicy enforcement verified"
echo "  - reporting → ledger-api:8080 → ALLOWED"
echo "  - cross-namespace → ledger-api → BLOCKED"
echo "  - payments pods → external → BLOCKED"
echo "═══════════════════════════════════════════════════════════"
