# Dodo Payments — Security & DevOps Engineer Assessment

> **Candidate:** Hareesh  
> **Role:** Security & DevOps Engineer  
> **Stack:** Kubernetes (kind) · GitHub Actions · Istio · Kyverno · Cosign · ArgoCD  
> **Constraint:** Entire assessment runs locally with free tooling — no cloud account required.

---

## Executive Summary

This repository demonstrates a **defence-in-depth security posture** for the `ledger-api` microservice — a PCI DSS-scoped payment processing workload handling transactions across 190+ countries. The work is structured across four tasks, each building on the previous:

```
    ┌────────────┐     ┌────────────┐     ┌────────────┐     ┌────────────┐
    │  Task 1    │────►│  Task 2    │────►│  Task 3    │────►│  Task 4    │
    │  Harden    │     │  Secure    │     │  Zero-Trust│     │  Recon &   │
    │  Workload  │     │  Pipeline  │     │  Mesh      │     │  Pen Test  │
    └────────────┘     └────────────┘     └────────────┘     └────────────┘
     signed image ──►  verified deploy ──► attack surface ──► security audit
```

---

## 📂 Task Index

| # | Task | Description | README |
|---|------|-------------|--------|
| 1 | **Deploy & Harden the Workload** | Non-root, read-only FS, Kyverno policies, PSS restricted, Sealed Secrets, RBAC | [📄 Task 1 README](./task-1/ledger-api-assignment/README.md) |
| 2 | **Secure CI/CD Pipeline & Supply Chain** | SAST, secrets scan, CVE scan, Cosign keyless signing, SLSA provenance, ArgoCD GitOps | [📄 Task 2 README](./task-2/ledger-api-assignment/README.md) |
| 3 | **Service Mesh & Zero-Trust (Istio)** | Istio mTLS STRICT, SPIFFE-based AuthorizationPolicy, NetworkPolicy defence-in-depth | [📄 Task 3 README](./task-3/ledger-api-assignment/README.md) |
| 4 | **Reconnaissance & Penetration Testing** | Passive OSINT on dodopayments.tech, OWASP Top 10 audit on ledger-api | [📄 Task 4 README](./task-4/README.md) |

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
| Container breakout via root | Kernel exploit → host takeover | Non-root UID, `readOnlyRootFilesystem`, capabilities dropped | [Task 1](./task-1/ledger-api-assignment/README.md) |
| Privileged pod deployed by rogue dev | Cluster compromise | Kyverno `enforce` policy + PSS `restricted` | [Task 1](./task-1/ledger-api-assignment/README.md) |
| Malicious dependency (supply chain) | Backdoor in production | Trivy FS scan + SBOM + Cosign signature | [Task 2](./task-2/ledger-api-assignment/README.md) |
| Leaked secret in Git history | Credential theft | Gitleaks hard-block + Sealed Secrets at runtime | [Task 1](./task-1/ledger-api-assignment/README.md), [Task 2](./task-2/ledger-api-assignment/README.md) |
| Drift from Git state (kubectl edit) | Undocumented change, audit gap | ArgoCD self-heal + auto-sync | [Task 2](./task-2/ledger-api-assignment/README.md) |
| Lateral movement after pod compromise | Access to payment data | Istio AuthorizationPolicy (SPIFFE) + NetworkPolicy | [Task 3](./task-3/ledger-api-assignment/README.md) |
| Eavesdropping on service-to-service traffic | Card data interception | mTLS STRICT (automatic, no app changes) | [Task 3](./task-3/ledger-api-assignment/README.md) |
| Unknown attack surface | Exploitable endpoints | Passive recon + OWASP pen test | [Task 4](./task-4/README.md) |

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

> Detailed rationale for each decision is documented in the respective task README (linked above).

---

## Repository Structure

```
.
├── README.md                              ← This file (top-level summary)
├── .github/workflows/
│   └── secure-pipeline.yml                ← GitHub Actions CI/CD (Task 2)
├── images/                                ← Shared evidence screenshots
│
├── task-1/ledger-api-assignment/          ← Workload hardening
│   ├── README.md                          ← Task 1 approach & design
│   ├── app/                               ← Multi-stage Dockerfile
│   └── deploy/                            ← K8s manifests, policies, RBAC
│
├── task-2/ledger-api-assignment/          ← Secure CI/CD & supply chain
│   ├── README.md                          ← Task 2 approach & design
│   ├── argocd/                            ← ArgoCD manifests + demo scripts
│   └── app/                               ← Patched Dockerfile
│
├── task-3/ledger-api-assignment/          ← Service mesh & zero-trust
│   ├── README.md                          ← Task 3 approach & design
│   ├── istio/                             ← PeerAuth, AuthzPolicy, Gateway
│   ├── network-policies/                  ← L3/L4 defence-in-depth
│   ├── deploy/                            ← Mesh-injected workloads
│   ├── scripts/                           ← Demo scripts
│   └── certificates.md                    ← Certificate lifecycle explanation
│
└── task-4/                                ← Reconnaissance & pen test
    ├── README.md                          ← Task 4 approach & design
    ├── recon/                             ← Passive OSINT findings
    └── pentest/                           ← OWASP vulnerability assessment
```

---

## Quick Start — Reproduce Everything

### Prerequisites (all free)
```bash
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
./scripts/setup-cluster.sh && ./scripts/demo.sh

# 3. Task 2 — Pipeline runs automatically on git push
git push origin main
# View: GitHub → Actions tab → secure-pipeline

# 4. Task 3 — Install Istio + apply zero-trust policies
istioctl install --set profile=demo --set components.cni.enabled=true -y
kubectl label namespace payments istio-injection=enabled --overwrite
kubectl rollout restart deployment -n payments
kubectl apply -f task-3/ledger-api-assignment/istio/
kubectl apply -f task-3/ledger-api-assignment/network-policies/

# 5. Task 4 — See task-4/README.md for detailed steps
```

---

## Evidence

Each task README contains an **Evidence** section with screenshot placeholders. All screenshots are stored in the `images/` directory and linked inline.

---

## Author

**Hareesh** — Security & DevOps Engineer candidate for Dodo Payments.
