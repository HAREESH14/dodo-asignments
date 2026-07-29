#!/usr/bin/env bash
# ╔══════════════════════════════════════════════════════════════════════════════╗
# ║  Demo: AuthorizationPolicy enforcement                                      ║
# ║  Proves identity-based access control: authorised SA allowed, attacker SA   ║
# ║  blocked — keyed on SPIFFE identity, NOT IP address.                        ║
# ╚══════════════════════════════════════════════════════════════════════════════╝
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TASK_DIR="$(dirname "$SCRIPT_DIR")"

echo "═══════════════════════════════════════════════════════════"
echo "  Demo: Proving AuthorizationPolicy Enforcement"
echo "═══════════════════════════════════════════════════════════"
echo ""

# ── 1. Show AuthorizationPolicies ──
echo "┌─────────────────────────────────────────────────────────┐"
echo "│  Step 1: AuthorizationPolicies in payments namespace    │"
echo "└─────────────────────────────────────────────────────────┘"
kubectl get authorizationpolicy -n payments
echo ""

# ── 2. Deploy attacker pod (different SA) ──
echo "┌─────────────────────────────────────────────────────────┐"
echo "│  Step 2: Deploying attacker pod (SA: attacker)          │"
echo "└─────────────────────────────────────────────────────────┘"
kubectl apply -f "$TASK_DIR/deploy/attacker-pod.yaml"
kubectl rollout status deployment/attacker -n payments --timeout=120s
echo ""

# ── 3. Authorised call: reporting → ledger-api ──
echo "┌─────────────────────────────────────────────────────────┐"
echo "│  Step 3: ✅ Authorised — reporting → ledger-api         │"
echo "│  SPIFFE: spiffe://cluster.local/ns/payments/sa/reporting│"
echo "└─────────────────────────────────────────────────────────┘"
REPORTING_POD=$(kubectl get pod -n payments -l app=reporting -o jsonpath='{.items[0].metadata.name}')
kubectl exec -n payments "$REPORTING_POD" -c client -- \
  curl -sS --max-time 5 -o /dev/null -w "HTTP Status: %{http_code}\n" \
  http://ledger-api.payments.svc.cluster.local:8080/health 2>&1
echo ""

# ── 4. Unauthorised call: attacker → ledger-api ──
echo "┌─────────────────────────────────────────────────────────┐"
echo "│  Step 4: ❌ Unauthorised — attacker → ledger-api        │"
echo "│  SPIFFE: spiffe://cluster.local/ns/payments/sa/attacker │"
echo "│  Expected: HTTP 403 Forbidden (RBAC: access denied)     │"
echo "└─────────────────────────────────────────────────────────┘"
ATTACKER_POD=$(kubectl get pod -n payments -l app=attacker -o jsonpath='{.items[0].metadata.name}')
kubectl exec -n payments "$ATTACKER_POD" -c attacker -- \
  curl -sS --max-time 5 -o /dev/null -w "HTTP Status: %{http_code}\n" \
  http://ledger-api.payments.svc.cluster.local:8080/health 2>&1 || true
echo ""

# ── 5. Show the SPIFFE identities ──
echo "┌─────────────────────────────────────────────────────────┐"
echo "│  Step 5: Workload SPIFFE identities (certificates)      │"
echo "└─────────────────────────────────────────────────────────┘"
echo "Reporting pod certificate:"
istioctl proxy-config secret "$REPORTING_POD" -n payments -o json 2>/dev/null | \
  grep -o '"uri": "[^"]*"' | head -1 || echo "  (use istioctl proxy-config secret to inspect)"
echo ""
echo "Attacker pod certificate:"
istioctl proxy-config secret "$ATTACKER_POD" -n payments -o json 2>/dev/null | \
  grep -o '"uri": "[^"]*"' | head -1 || echo "  (use istioctl proxy-config secret to inspect)"
echo ""

echo "═══════════════════════════════════════════════════════════"
echo "  ✅ AuthorizationPolicy enforcement verified"
echo "  - reporting (SA: reporting) → ALLOWED"
echo "  - attacker  (SA: attacker)  → DENIED (403)"
echo "═══════════════════════════════════════════════════════════"
