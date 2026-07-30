# Task 2 — Secure CI/CD Pipeline & Supply Chain

> **Objective:** Rebuild the delivery path so security is enforced by the pipeline, not by good intentions. Every image that reaches the cluster is scanned, signed, attested, and deployed through GitOps.

---

## Architecture

```
┌─────────────────────────────────────────────────────────────────────────────┐
│                        GitHub Actions Pipeline                               │
│                                                                              │
│  Stage 1-3 (Parallel Security Gates)                                        │
│  ┌──────────┐  ┌──────────┐  ┌──────────┐                                  │
│  │  SAST    │  │ Secrets  │  │  Deps    │                                  │
│  │ Semgrep  │  │ Gitleaks │  │  Trivy   │                                  │
│  │  ⚠️WARN  │  │ 🛑BLOCK  │  │ 🛑BLOCK  │                                  │
│  └────┬─────┘  └────┬─────┘  └────┬─────┘                                  │
│       │              │              │         SARIF → GitHub Security Tab    │
│       └──────────────┼──────────────┘                                       │
│                      ▼                                                       │
│  Stage 4: Build → Scan → Sign → Push                                       │
│  ┌──────────────────────────────────────────────────────────────────────┐   │
│  │  docker build ──► Trivy Image Scan ──► Cosign Sign ──► GHCR push   │   │
│  │      │              🛑CRITICAL=BLOCK     (keyless)                   │   │
│  │      │                                     │                         │   │
│  │      └── SBOM + Provenance ────────────────┘                         │   │
│  │                                      SLSA Attestation                │   │
│  └──────────────────────────────────────────────────────────────────────┘   │
│                      │                                                       │
│  Stage 5: Update manifest + git push (GitOps trigger)                       │
└──────────────────────┬──────────────────────────────────────────────────────┘
                       ▼
┌─────────────────────────────────────────────────────────────────────────────┐
│                         ArgoCD (GitOps)                                      │
│                                                                              │
│   Watches: main branch → deploy/ path                                       │
│   Auto-sync: ✅   Self-heal: ✅   Prune: ✅                                │
│                                                                              │
│   Drift (kubectl edit) → auto-reverted within ~30 seconds                   │
└─────────────────────────────────────────────────────────────────────────────┘
```

---

## Security Gates — Fail Policies

Every gate has a clear, documented fail policy:

| # | Gate | Tool | Action | Rationale |
|---|------|------|--------|-----------|
| 1 | **SAST** | Semgrep | ⚠️ **Warn only** | Code pattern findings need human review; auto-blocking causes false positive fatigue |
| 2 | **Secrets** | Gitleaks | 🛑 **Hard block** | A leaked secret is an immediate compromise — zero tolerance |
| 3 | **Dependency CVEs** | Trivy FS | 🛑 **Hard block** (CRITICAL) | Known exploitable vulnerabilities in dependencies must not ship |
| 4 | **Image CVEs** | Trivy Image | 🛑 **Hard block** (CRITICAL) | OS-level vulnerabilities in the final image |
| 5 | **Image Signing** | Cosign keyless | 🛑 **Hard block** | Unsigned images cannot prove provenance |
| 6 | **Provenance** | SLSA attestation | 🛑 **Hard block** | Proves the image was built by this specific workflow in this repo |

### Handling CVEs With No Fix Yet

When a vulnerability exists in a base OS package with no upstream fix:

1. **Document it** in `.trivyignore` with the CVE ID, package name, and reason
2. **Set severity thresholds** — only CRITICAL blocks; HIGH generates warnings
3. **Review weekly** — remove entries when upstream releases a fix
4. **Track risk** — unfixable CVEs are logged in `fail-policies.md` with compensating controls

---

## Design Decisions & Trade-Offs

### Why Cosign Keyless Over Key-Based Signing?

| Factor | Keyless (Chose ✅) | Key-Based |
|--------|-------------------|-----------|
| Key management | None — bound to GitHub OIDC | Must store/rotate private key |
| Key leak risk | Impossible — no key exists | Leaked key = anyone can sign |
| Verification | Anyone can verify (public Rekor log) | Need to distribute public key |
| Identity | Proves "built by this GitHub workflow" | Proves "someone with the key signed it" |

**Trade-off:** Keyless requires connectivity to Sigstore's public infrastructure. For air-gapped environments, key-based would be necessary.

### Why ArgoCD Over Flux?

| Factor | ArgoCD (Chose ✅) | Flux |
|--------|-------------------|------|
| UI | Rich web UI for drift visualization | CLI-only |
| Drift detection | Visual diff in UI | Requires CLI/API queries |
| Learning curve | Easier for demo/presentation | More GitOps-native |
| Resource footprint | Heavier (~500MB RAM) | Lighter (~200MB RAM) |

**Trade-off:** ArgoCD uses more resources, but its UI makes drift detection + self-heal much easier to demonstrate and screenshot for this assessment.

### Why SARIF Upload?

SARIF (Static Analysis Results Interchange Format) sends scanner findings to GitHub's **Security tab**, giving:
- **Unified view** — Semgrep, Gitleaks, Trivy all in one place
- **PR annotations** — developers see findings inline during code review
- **State tracking** — GitHub tracks new, fixed, and reopened findings across commits

### Why Separate Trivy Scans (Report vs. Block)?

We run Trivy **twice** on the image:
1. **Report scan** (`exit-code: 0`) — generates a full SARIF report with ALL severities for the Security tab
2. **Block scan** (`exit-code: 1`, `severity: CRITICAL`) — fails the pipeline only on CRITICAL CVEs

This avoids the problem where a HIGH-severity OS CVE with no fix blocks every deployment indefinitely.

---

## File Structure

```
task-2/ledger-api-assignment/
├── README.md                          ← This file
├── fail-policies.md                   ← Detailed gate fail policy rationale
├── .trivyignore                       ← Documented CVE exceptions
├── .gitleaks.toml                     ← False-positive tuning
├── app/
│   ├── Dockerfile                     ← Updated base image (python:3.12-slim-bookworm)
│   ├── app.py                         ← Application code
│   └── requirements.txt              ← Pinned dependencies
├── argocd/
│   ├── application.yaml               ← ArgoCD Application (auto-sync + self-heal)
│   ├── project.yaml                   ← ArgoCD Project (least-privilege scoping)
│   ├── install.sh                     ← One-shot ArgoCD installation
│   ├── demo-drift.sh                  ← Drift detection + self-heal demo
│   └── verify-image.sh               ← Cosign signature verification
└── deploy/
    ├── deployment.yaml                ← K8s deployment (image digest updated by CI)
    ├── policies/
    │   └── verify-image-signature.yaml ← Kyverno: enforce signed images
    └── rollout-canary.yaml            ← Bonus: Argo Rollouts canary strategy

.github/workflows/
└── secure-pipeline.yml                ← Full 5-stage secure pipeline
```

---

## How to Run

### The Pipeline (Automatic)
```bash
# Push to main → triggers the full pipeline automatically
git add .
git commit -m "feat: secure pipeline"
git push origin main

# View results: GitHub → Actions tab → secure-pipeline
# Security findings: GitHub → Security tab → Code scanning alerts
```

### ArgoCD (Local Cluster)
```bash
# Install ArgoCD on your kind cluster
chmod +x argocd/install.sh
./argocd/install.sh

# Access ArgoCD UI
kubectl port-forward svc/argocd-server -n argocd 8443:443
# Open: https://localhost:8443

# Demo drift detection + self-heal
chmod +x argocd/demo-drift.sh
./argocd/demo-drift.sh
```

### Verify Image Signature
```bash
cosign verify \
  --certificate-identity-regexp="https://github.com/HAREESH14/dodo-asignments" \
  --certificate-oidc-issuer="https://token.actions.githubusercontent.com" \
  ghcr.io/hareesh14/ledger-api:<sha>
```

---

## Evidence (Screenshots)

> **Instructions:** Place your screenshots in the `images/` folder at the repo root, then uncomment and update the paths below.

<!-- 
To add a screenshot, use this format:
![Description](../../images/your-screenshot-name.png)

The ../../images/ path goes up from task-2/ledger-api-assignment/ to the repo root images/ folder.
-->

### 1. GitHub Actions Pipeline — All Stages Passing
<!-- ![Pipeline passing](../../images/REPLACE_WITH_YOUR_SCREENSHOT.png) -->

### 2. SARIF Findings in GitHub Security Tab
<!-- ![SARIF security tab](../../images/REPLACE_WITH_YOUR_SCREENSHOT.png) -->

### 3. Cosign Verify Output (Image Signed by Workflow)
<!-- ![Cosign verify](../../images/REPLACE_WITH_YOUR_SCREENSHOT.png) -->

### 4. ArgoCD UI — Synced Application
<!-- ![ArgoCD synced](../../images/REPLACE_WITH_YOUR_SCREENSHOT.png) -->

### 5. Drift Detection + Self-Heal Demo
<!-- ![Drift self-heal](../../images/REPLACE_WITH_YOUR_SCREENSHOT.png) -->

---

## Deliverable Checklist

- [x] Full `secure-pipeline.yml` with 5 stages (SAST, secrets, deps, build+scan+sign, deploy)
- [x] SARIF uploads to GitHub Security tab (Semgrep, Gitleaks, Trivy)
- [x] Cosign keyless signing + SLSA provenance attestation
- [x] Documented fail policies for each gate
- [x] `.trivyignore` with CVE exception documentation
- [x] ArgoCD Application + Project manifests
- [x] Drift detection + self-heal demo script
- [x] Cosign verify script
- [x] **Bonus:** Canary rollout strategy (Argo Rollouts)
- [x] **Bonus:** SARIF for all scanners
