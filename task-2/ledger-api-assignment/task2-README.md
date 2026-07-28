# Task 2 — Secure CI/CD Pipeline & Supply Chain

> **Objective**: Rebuild the delivery path so security is enforced by the pipeline,
> not by good intentions. Every image that reaches the cluster is scanned, signed,
> attested, and deployed through GitOps.

---

## 🏗️ Architecture

```
┌─────────────────────────────────────────────────────────────────────────┐
│                        GitHub Actions Pipeline                         │
│                                                                        │
│  ┌──────────┐  ┌──────────┐  ┌──────────┐                             │
│  │  SAST    │  │ Secrets  │  │  Deps    │                             │
│  │ Semgrep  │  │ Gitleaks │  │  Trivy   │     Stage 1-3 (parallel)    │
│  │  ⚠️WARN  │  │ 🛑BLOCK  │  │ 🛑BLOCK  │                             │
│  └────┬─────┘  └────┬─────┘  └────┬─────┘                             │
│       └──────────────┼──────────────┘                                  │
│                      ▼                                                 │
│  ┌─────────────────────────────────────────────────────────────────┐   │
│  │              Stage 4: Build → Scan → Sign → Push               │   │
│  │                                                                 │   │
│  │  docker build ──► Trivy Image Scan ──► Cosign Sign ──► GHCR   │   │
│  │      │            🛑 BLOCK if CVE       (keyless)       push   │   │
│  │      │                                     │                   │   │
│  │      └── SBOM + Provenance ────────────────┘                   │   │
│  │                                            │                   │   │
│  │                                    SLSA Attestation            │   │
│  └─────────────────────────────────────────────────────────────────┘   │
│                      │                                                 │
│                      ▼                                                 │
│  ┌─────────────────────────────────────────────────────────────────┐   │
│  │        Stage 5: Update Manifest (GitOps trigger)               │   │
│  │  sed digest into deployment.yaml ──► git commit + push         │   │
│  └─────────────────────────────────────────────────────────────────┘   │
└─────────────────────────────────────────────────────────────────────────┘
                       │
                       ▼
┌─────────────────────────────────────────────────────────────────────────┐
│                        ArgoCD (GitOps)                                  │
│                                                                        │
│   Watches: main branch → deploy/ path                                  │
│   Auto-sync: ✅   Prune: ✅   Self-heal: ✅                            │
│                                                                        │
│   Drift detected (kubectl edit) → auto-reverted within ~30 seconds     │
│                                                                        │
│   ┌─────────────┐     ┌─────────────┐     ┌─────────────┐             │
│   │  Kyverno    │     │  payments   │     │  Cosign     │             │
│   │  Verify     │────►│  namespace  │◄────│  Verify     │             │
│   │  Signature  │     │  (deploy)   │     │  on Admit   │             │
│   └─────────────┘     └─────────────┘     └─────────────┘             │
└─────────────────────────────────────────────────────────────────────────┘
```

---

## 📁 File Structure

```
.github/workflows/
├── build.yml                    # Original insecure pipeline (kept for reference)
└── secure-pipeline.yml          # ✅ Full secure pipeline (5 stages)

argocd/
├── application.yaml             # ArgoCD Application (auto-sync + self-heal)
├── project.yaml                 # ArgoCD Project (least-privilege scoping)
├── install.sh                   # One-shot ArgoCD installation
├── demo-drift.sh                # Drift detection + self-heal demo
└── verify-image.sh              # Cosign signature verification

deploy/policies/
└── verify-image-signature.yaml  # Kyverno: enforce signed images

deploy/
└── rollout-canary.yaml          # Bonus: Argo Rollouts canary strategy

.gitleaks.toml                   # Gitleaks false-positive tuning
.trivyignore                     # Documented CVE exceptions
fail-policies.md                 # Gate fail policy document
```

---

## 🔐 Security Gates

| # | Gate | Tool | Policy | SARIF Upload |
|---|------|------|--------|-------------|
| 1 | SAST | Semgrep | ⚠️ Warn | ✅ `semgrep` category |
| 2 | Secrets | Gitleaks | 🛑 Hard block | ✅ `gitleaks` category |
| 3 | Dependencies | Trivy FS | 🛑 Hard block (CRITICAL/HIGH) | ✅ `trivy-fs` category |
| 4 | Image CVEs | Trivy Image | 🛑 Hard block (CRITICAL/HIGH) | ✅ `trivy-image` category |
| 5 | Image Signing | Cosign (keyless) | 🛑 Hard block | N/A |
| 6 | Provenance | GitHub Attestations | 🛑 Hard block | N/A |

> See [fail-policies.md](fail-policies.md) for detailed rationale on each gate.

---

## 🚀 How to Run Locally

### Prerequisites
```bash
# Tools needed (all free, no cloud account)
# - kind cluster (from Task 1)
# - kubectl
# - cosign (for verification)
# - argocd CLI (optional, for ArgoCD management)
```

### 1. Push to GitHub (triggers pipeline)
```bash
# The secure pipeline runs automatically on push to main or PR
git add .
git commit -m "feat: add secure CI/CD pipeline"
git push origin main
```

### 2. Install ArgoCD on your kind cluster
```bash
chmod +x argocd/install.sh
./argocd/install.sh
```

### 3. Access ArgoCD UI
```bash
kubectl port-forward svc/argocd-server -n argocd 8443:443
# Open: https://localhost:8443
# Login with the password printed by install.sh
```

### 4. Demo drift detection
```bash
chmod +x argocd/demo-drift.sh
./argocd/demo-drift.sh
```

### 5. Verify image signature
```bash
chmod +x argocd/verify-image.sh
IMAGE=$(grep 'image:' deploy/deployment.yaml | awk '{print $2}')
./argocd/verify-image.sh "$IMAGE"
```

---

## 🎯 Design Decisions

### Why Keyless Cosign?
- **No key management** — no secret key to rotate, store, or accidentally leak
- **Tied to identity** — signature proves the image was built by *this* GitHub Actions workflow in *this* repo
- **Transparent** — every signature is logged in Sigstore's public transparency log (Rekor)
- **Verifiable by anyone** — no need to share a public key

### Why ArgoCD over kubectl apply?
- **Git is truth** — the cluster state is always a reflection of the Git repo
- **Drift detection** — if someone runs `kubectl edit`, ArgoCD detects and reverts it
- **Audit trail** — every deployment is a Git commit with author, message, and diff
- **Separation of concerns** — CI builds and scans; CD deploys. They're decoupled.

### Why SARIF?
- **Unified view** — all scanner findings (Semgrep, Gitleaks, Trivy) appear in one place: GitHub's Security tab
- **PR annotations** — developers see findings inline in code review
- **State tracking** — GitHub tracks which findings are new, fixed, or reopened across commits

### Why Canary Rollout? (Bonus)
- **Risk reduction** — new versions get 10% traffic first, observed for 2 minutes before promotion
- **Automatic rollback** — if the canary fails health checks, Argo Rollouts auto-reverts
- **Zero downtime** — users on the stable version are unaffected during rollout

---

## ✅ Deliverables Checklist

- [x] Full `secure-pipeline.yml` with 5 stages
- [x] SARIF uploads to GitHub Security tab (4 categories)
- [x] Cosign keyless signing + verification output
- [x] SLSA provenance attestation
- [x] Fail policy document (`fail-policies.md`)
- [x] ArgoCD Application + Project manifests
- [x] ArgoCD install script
- [x] Drift detection + self-heal demo script
- [x] Kyverno policy: verify image signatures
- [x] `.trivyignore` with documented exception policy
- [x] `.gitleaks.toml` with false-positive tuning
- [x] Cosign verify script
- [x] **Bonus**: Canary rollout strategy (Argo Rollouts)
- [x] **Bonus**: SARIF upload for all scanners
- [ ] Pipeline run screenshot (capture after first push)
- [ ] Drift detection screenshot (capture after ArgoCD demo)
- [ ] Cosign verify output screenshot (capture after signing)
