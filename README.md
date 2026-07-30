# Dodo Payments — Security & DevOps Engineer Assessment

> **Candidate:** Hareesh  
> **Role:** Security & DevOps Engineer  
> **Stack:** Kubernetes (kind) · GitHub Actions · Istio · Kyverno · Cosign · ArgoCD  
> **Constraint:** Entire assessment runs locally with free tooling — no cloud account required.

---

## Executive Summary

This repository demonstrates a **defence-in-depth security posture** for the `ledger-api` microservice — a PCI DSS-scoped payment processing workload handling transactions across 190+ countries. The work is structured across four tasks, each building on the previous:

```mermaid
graph LR
    T1["Task 1<br/>Harden Workload"]
    T2["Task 2<br/>Secure Pipeline"]
    T3["Task 3<br/>Zero-Trust Mesh"]
    T4["Task 4<br/>Recon & Pen Test"]

    T1 -->|"signed image"| T2
    T2 -->|"verified deploy"| T3
    T3 -->|"attack surface"| T4

    style T1 fill:#1a73e8,color:#fff
    style T2 fill:#34a853,color:#fff
    style T3 fill:#ea4335,color:#fff
    style T4 fill:#fbbc04,color:#000
```

| Task | What It Does | Key Deliverable |
|------|-------------|-----------------|
| [**Task 1**](task-1/ledger-api-assignment/README.md) | Harden the workload — non-root, read-only FS, Kyverno policies, PSS restricted | Production-grade K8s deployment |
| [**Task 2**](task-2/ledger-api-assignment/README.md) | Secure CI/CD — SAST, secrets, CVE scan, Cosign signing, SLSA provenance | GitHub Actions pipeline + ArgoCD GitOps |
| [**Task 3**](task-3/ledger-api-assignment/README.md) | Zero-trust mesh — Istio mTLS STRICT, SPIFFE-based AuthzPolicy, NetworkPolicy | Identity-based access control |
| [**Task 4**](task-4/README.md) | Recon & pen test — passive OSINT on dodopayments.tech + OWASP audit on ledger-api | Professional security assessment report |

---

## Architecture Overview

```
┌─────────────────────────────────────────────────────────────────────────────────┐
│                            Developer Workflow                                   │
│                                                                                 │
│   git push ──► GitHub Actions ──► SAST / Secrets / CVE ──► Build ──► Sign     │
│                                                    │                            │
│                                                    ▼                            │
│                                              GHCR (signed image)               │
│                                                    │                            │
│                                                    ▼                            │
│   ┌────────────────────────────────────────────────────────────────────────┐    │
│   │                    ArgoCD (GitOps)                                      │    │
│   │   Git repo = source of truth · auto-sync · drift detection · self-heal │    │
│   └──────────────────────────────┬─────────────────────────────────────────┘    │
│                                  ▼                                              │
│   ┌────────────────────────────────────────────────────────────────────────┐    │
│   │                 Kind Cluster (Local Kubernetes)                         │    │
│   │                                                                        │    │
│   │   ┌──── istio-system ────────────────────────────────────────────┐     │    │
│   │   │  istiod (CA + xDS)  ·  ingress-gw  ·  egress-gw  ·  CNI    │     │    │
│   │   └─────────────────────────────────────────────────────────────┘     │    │
│   │                                                                        │    │
│   │   ┌──── payments namespace (PCI CDE) ────────────────────────────┐    │    │
│   │   │                                                               │    │    │
│   │   │   PSS restricted · Istio sidecar injection · NetworkPolicy   │    │    │
│   │   │                                                               │    │    │
│   │   │   ┌────────────┐   mTLS    ┌────────────┐                   │    │    │
│   │   │   │ ledger-api │◄─────────►│ reporting  │  ✅ ALLOWED       │    │    │
│   │   │   │ (2/2 pods) │           │ (2/2 pods) │  (SPIFFE ID)      │    │    │
│   │   │   └────────────┘           └────────────┘                   │    │    │
│   │   │        ▲                                                     │    │    │
│   │   │        │ ❌ 403 DENIED                                      │    │    │
│   │   │   ┌────────────┐                                             │    │    │
│   │   │   │  attacker  │  (wrong SA — not in AuthorizationPolicy)   │    │    │
│   │   │   └────────────┘                                             │    │    │
│   │   └──────────────────────────────────────────────────────────────┘    │    │
│   │                                                                        │    │
│   │   Kyverno: enforce non-root · enforce signed images · require probes  │    │
│   └────────────────────────────────────────────────────────────────────────┘    │
└─────────────────────────────────────────────────────────────────────────────────┘
```

---

## Threat-Driven Design Philosophy

Every control in this repository was chosen to address a **specific threat**, not as checkbox compliance:

| Threat | Impact | Control | Task |
|--------|--------|---------|------|
| Container breakout via root | Kernel exploit → host takeover | Non-root UID, `readOnlyRootFilesystem`, capabilities dropped | 1 |
| Privileged pod deployed by rogue dev | Cluster compromise | Kyverno `enforce` policy + PSS `restricted` | 1 |
| Malicious dependency (supply chain) | Backdoor in production | Trivy FS scan + SBOM + Cosign signature | 2 |
| Leaked secret in Git history | Credential theft | Gitleaks hard-block + Sealed Secrets at runtime | 1, 2 |
| Drift from Git state (kubectl edit) | Undocumented change, audit gap | ArgoCD self-heal + auto-sync | 2 |
| Lateral movement after pod compromise | Access to payment data | Istio AuthorizationPolicy (SPIFFE) + NetworkPolicy | 3 |
| Eavesdropping on service-to-service traffic | Card data interception | mTLS STRICT (automatic, no app changes) | 3 |
| Unknown attack surface | Exploitable endpoints | Passive recon + OWASP pen test | 4 |

---

## Key Trade-Offs & Decisions

| Decision | Alternative Considered | Why This Way |
|----------|----------------------|--------------|
| **Kyverno** over OPA/Gatekeeper | OPA requires Rego (new language); Gatekeeper has steeper learning curve | Kyverno uses native K8s YAML — readable, auditable, beginner-friendly |
| **Cosign keyless** over key-based | Key-based requires secret storage and rotation | Keyless ties to GitHub OIDC identity — no keys to leak |
| **ArgoCD** over Flux | Flux is lighter but CLI-only | ArgoCD has UI for drift visualization + easier demo |
| **PSS baseline** with Istio (not restricted) | PSS restricted blocks Istio CNI/init containers | Baseline + Istio CNI plugin = sidecars work. Audit/warn still set to restricted |
| **Istio CNI plugin** over init-container | Default Istio uses init container needing NET_ADMIN + root | CNI runs at node level — pod never needs elevated privileges. Compatible with PSS |
| **Defence-in-depth** (NetworkPolicy + Istio) | Could rely on Istio alone | NetworkPolicy catches pre-injection traffic, UDP, and control-plane bypass |

---

## Repository Structure

```
.
├── README.md                              ← This file (top-level summary)
├── .github/workflows/
│   └── secure-pipeline.yml                ← GitHub Actions CI/CD (Task 2)
│
├── task-1/ledger-api-assignment/          ← Workload hardening
│   ├── README.md                          ← Task 1 approach & design
│   ├── app/                               ← Multi-stage Dockerfile
│   ├── deploy/                            ← K8s manifests, policies, RBAC
│   └── images/                            ← Screenshots (linked in README)
│
├── task-2/ledger-api-assignment/          ← Secure CI/CD & supply chain
│   ├── README.md                          ← Task 2 approach & design
│   ├── argocd/                            ← ArgoCD manifests + demo scripts
│   ├── app/                               ← Patched Dockerfile
│   └── images/                            ← Screenshots (linked in README)
│
├── task-3/ledger-api-assignment/          ← Service mesh & zero-trust
│   ├── README.md                          ← Task 3 approach & design
│   ├── istio/                             ← PeerAuth, AuthzPolicy, Gateway
│   ├── network-policies/                  ← L3/L4 defence-in-depth
│   ├── deploy/                            ← Mesh-injected workloads
│   ├── scripts/                           ← Demo scripts (mTLS, authz, netpol)
│   ├── certificates.md                    ← Certificate lifecycle explanation
│   └── images/                            ← Screenshots (linked in README)
│
├── task-4/                                ← Reconnaissance & pen test
│   ├── README.md                          ← Task 4 approach & design
│   ├── recon/                             ← Passive OSINT findings
│   ├── pentest/                           ← OWASP vulnerability assessment
│   └── images/                            ← Screenshots (linked in README)
│
└── images/                                ← Shared evidence screenshots
```

---

## Quick Start — Reproduce Everything

### Prerequisites (all free)
```bash
# Required tools
docker --version          # Docker Desktop
kind --version            # Kubernetes in Docker
kubectl version --client  # Kubernetes CLI
helm version              # Helm package manager
```

### Step-by-Step
```bash
# 1. Clone the repository
git clone https://github.com/HAREESH14/dodo-asignments.git
cd dodo-asignments

# 2. Task 1 — Create cluster + deploy hardened workload
cd task-1/ledger-api-assignment/deploy
./scripts/setup-cluster.sh
./scripts/demo.sh

# 3. Task 2 — Pipeline runs automatically on git push
git push origin main
# Then visit: GitHub → Actions tab → secure-pipeline

# 4. Task 3 — Install Istio + apply zero-trust policies
cd task-3/ledger-api-assignment
istioctl install --set profile=demo --set components.cni.enabled=true -y
kubectl label namespace payments istio-injection=enabled --overwrite
kubectl rollout restart deployment -n payments
kubectl apply -f istio/ -f network-policies/

# 5. Task 4 — Review recon report + run pen test commands
# See task-4/README.md for detailed steps
```

---

## Evidence

Each task folder contains an `images/` directory with screenshots proving every control works. Screenshots are referenced inline in each task's README.

---

## Author

**Hareesh** — Security & DevOps Engineer candidate for Dodo Payments.
