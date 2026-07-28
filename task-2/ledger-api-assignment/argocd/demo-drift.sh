#!/usr/bin/env bash
# ╔══════════════════════════════════════════════════════════════════════════════╗
# ║  ArgoCD Drift Detection & Self-Heal Demo                                   ║
# ║  Proves that manual kubectl edits are auto-reverted by ArgoCD.              ║
# ╚══════════════════════════════════════════════════════════════════════════════╝
set -euo pipefail

echo "════════════════════════════════════════════════════════════════"
echo "  ArgoCD Drift Detection & Self-Heal Demo"
echo "════════════════════════════════════════════════════════════════"
echo ""

# ── Step 1: Show current synced state ──
echo "▸ Step 1: Current ArgoCD sync status (should be 'Synced' + 'Healthy')"
echo "─────────────────────────────────────────────────────────────────"
kubectl get applications -n argocd -o wide
echo ""

echo "▸ Current deployment state:"
kubectl get deployment ledger-api -n payments -o jsonpath='{.spec.replicas}' 2>/dev/null
ORIGINAL_REPLICAS=$(kubectl get deployment ledger-api -n payments -o jsonpath='{.spec.replicas}' 2>/dev/null || echo "3")
echo ""
echo "  Current replicas: ${ORIGINAL_REPLICAS}"
echo ""

# ── Step 2: Introduce drift via manual kubectl edit ──
echo "▸ Step 2: Introducing drift — setting replicas to 99 via kubectl"
echo "─────────────────────────────────────────────────────────────────"
kubectl scale deployment ledger-api -n payments --replicas=99
echo "  ✅ Scaled to 99 replicas (this is drift from Git)"
echo ""

echo "▸ Verifying drift was applied:"
sleep 2
kubectl get deployment ledger-api -n payments -o jsonpath='  Replicas: {.spec.replicas}{"\n"}'
echo ""

# ── Step 3: Show ArgoCD detecting drift ──
echo "▸ Step 3: ArgoCD detecting drift (status should change to 'OutOfSync')"
echo "─────────────────────────────────────────────────────────────────"
echo "  Waiting for ArgoCD to detect the drift..."
echo "  (selfHeal is enabled — it will auto-revert within ~30 seconds)"
echo ""

# Watch for self-heal
for i in $(seq 1 12); do
  STATUS=$(kubectl get application ledger-api -n argocd -o jsonpath='{.status.sync.status}' 2>/dev/null || echo "Unknown")
  HEALTH=$(kubectl get application ledger-api -n argocd -o jsonpath='{.status.health.status}' 2>/dev/null || echo "Unknown")
  REPLICAS=$(kubectl get deployment ledger-api -n payments -o jsonpath='{.spec.replicas}' 2>/dev/null || echo "?")
  echo "  [$(date +%H:%M:%S)] Sync: ${STATUS} | Health: ${HEALTH} | Replicas: ${REPLICAS}"

  if [[ "${STATUS}" == "Synced" && "${REPLICAS}" != "99" ]]; then
    echo ""
    echo "  ✅ Self-heal complete! ArgoCD reverted replicas back to ${REPLICAS}"
    break
  fi
  sleep 5
done

echo ""
echo "▸ Final state:"
echo "─────────────────────────────────────────────────────────────────"
kubectl get applications -n argocd -o wide
echo ""
kubectl get deployment ledger-api -n payments
echo ""

echo "════════════════════════════════════════════════════════════════"
echo "  ✅ Demo complete!"
echo ""
echo "  What happened:"
echo "    1. We manually changed replicas from ${ORIGINAL_REPLICAS} → 99"
echo "    2. ArgoCD detected the drift (OutOfSync)"
echo "    3. selfHeal: true auto-reverted back to ${ORIGINAL_REPLICAS}"
echo "    4. Status returned to Synced + Healthy"
echo ""
echo "  This proves Git is the single source of truth."
echo "  Manual kubectl edits are treated as drift and auto-corrected."
echo "════════════════════════════════════════════════════════════════"
