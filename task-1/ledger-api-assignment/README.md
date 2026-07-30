# Task 1 — Deploy & Harden the Workload

> **Objective:** Transform the deliberately insecure `ledger-api` starter deployment into a production-grade, PCI DSS-compliant Kubernetes workload with defence-in-depth controls.

---

## Architecture

```
┌───────────────────────────────────────────────────────────────────────────┐
│                        Kind Cluster (dodo-payments)                       │
│                                                                           │
│  ┌────────── payments namespace ──────────────────────────────────────┐   │
│  │                                                                    │   │
│  │  Pod Security Standards: restricted (enforce/audit/warn)          │   │
│  │                                                                    │   │
│  │  ┌──────────────────────┐    ┌──────────────────────┐             │   │
│  │  │     ledger-api       │    │     reporting        │             │   │
│  │  │  ┌────────────────┐  │    │  ┌────────────────┐  │             │   │
│  │  │  │   Container    │  │    │  │   Container    │  │             │   │
│  │  │  │ • Non-root     │  │    │  │ • Non-root     │  │             │   │
│  │  │  │   (UID 10001)  │  │    │  │   (UID 10001)  │  │             │   │
│  │  │  │ • ReadOnly FS  │  │    │  │ • ReadOnly FS  │  │             │   │
│  │  │  │ • Drop ALL caps│  │    │  │ • Drop ALL caps│  │             │   │
│  │  │  │ • Seccomp      │  │    │  │ • Seccomp      │  │             │   │
│  │  │  │   RuntimeDefault│ │    │  │   RuntimeDefault│ │             │   │
│  │  │  │ • Limits set   │  │    │  │ • Limits set   │  │             │   │
│  │  │  │ • All 3 probes │  │    │  │ • All 3 probes │  │             │   │
│  │  │  └────────────────┘  │    │  └────────────────┘  │             │   │
│  │  │  SA: ledger-api      │    │  SA: reporting       │             │   │
│  │  │  automount: false    │    │  automount: false    │             │   │
│  │  └──────────────────────┘    └──────────────────────┘             │   │
│  │                                                                    │   │
│  │  Secrets: SealedSecrets (encrypted at rest, no plaintext in Git)  │   │
│  └────────────────────────────────────────────────────────────────────┘   │
│                                                                           │
│  ┌── Admission Control ──────────────────────────────────────────────┐   │
│  │  Kyverno Policies:                                                 │   │
│  │  • disallow-root (enforce)         — blocks root containers       │   │
│  │  • disallow-latest-tag (enforce)   — blocks :latest / untagged    │   │
│  │  • require-probes (audit)          — warns on missing probes      │   │
│  │  • require-requests-limits (audit) — warns on missing resources   │   │
│  └────────────────────────────────────────────────────────────────────┘   │
│                                                                           │
│  ┌── RBAC ───────────────────────────────────────────────────────────┐   │
│  │  Developer: read-only (pods, services, logs)                       │   │
│  │  Operator:  deploy (deployments, configmaps, rollouts)            │   │
│  │  Admin:     full access (secrets, policies, RBAC)                 │   │
│  └────────────────────────────────────────────────────────────────────┘   │
└───────────────────────────────────────────────────────────────────────────┘
```

---

## What Was Insecure (Before) vs. What We Fixed (After)

| Vulnerability | Risk | Fix Applied | Why This Fix |
|--------------|------|-------------|-------------|
| Container runs as **root** | Kernel exploit → host escape | `runAsNonRoot: true`, `runAsUser: 10001` | Non-root limits what an attacker can do even after container compromise |
| Writable root filesystem | Attacker drops malware/backdoor to disk | `readOnlyRootFilesystem: true` + tmpfs for `/tmp` | Immutable filesystem — nothing can be written except volatile temp data |
| All Linux capabilities available | `CAP_NET_RAW` enables packet sniffing | `capabilities: drop: [ALL]` | Removes all 40+ capabilities — pod can only do basic computation |
| No seccomp profile | 300+ syscalls available to attacker | `seccompProfile: RuntimeDefault` | Blocks dangerous syscalls (e.g., `ptrace`, `mount`, `reboot`) |
| No resource limits | CPU/memory DoS against the node | `requests` + `limits` set | Prevents a single pod from starving other workloads |
| No health probes | Crash goes undetected, stale pods serve traffic | `startupProbe`, `livenessProbe`, `readinessProbe` | Kubernetes auto-restarts failed pods and stops routing to unhealthy ones |
| `default` ServiceAccount auto-mounted | Pod gets API server token → privilege escalation | Dedicated SA + `automountServiceAccountToken: false` | Pod has zero access to the K8s API — can't list/modify cluster resources |
| Secrets in plaintext YAML | Anyone with repo access sees credentials | Sealed Secrets (encrypted in Git, decrypted only in-cluster) | Credentials never appear in Git history |
| No admission control | Anyone can deploy `:latest`, root, or unprobed pods | Kyverno policies (enforce + audit) | Prevents insecure workloads from ever running |

---

## Design Decisions & Trade-Offs

### Why Kyverno Over OPA/Gatekeeper?

| Factor | Kyverno | OPA/Gatekeeper |
|--------|---------|----------------|
| Policy language | Native K8s YAML | Rego (new language to learn) |
| Learning curve | Low — familiar syntax | High — Rego has unique semantics |
| Mutating support | Built-in | Requires separate webhook |
| Image verification | Built-in (Cosign) | Requires Connaisseur add-on |
| **Decision** | ✅ Chose this | Considered but rejected |

**Trade-off:** Kyverno is less flexible than Rego for complex logic, but for our use case (enforce/audit standard controls), YAML policies are more readable and auditable.

### Why Sealed Secrets Over Vault?

| Factor | Sealed Secrets | HashiCorp Vault |
|--------|---------------|-----------------|
| Complexity | Single controller + CLI | Full server + PKI + auth backends |
| Dependencies | None (self-contained) | Requires storage backend (Consul/etcd) |
| Free tier | Fully open source | Open source core, but complex to operate |
| **Decision** | ✅ Chose this | Overkill for local demo |

**Trade-off:** Vault is more powerful (dynamic secrets, rotation, audit log), but Sealed Secrets is sufficient for the requirement and has zero operational overhead.

### Why PSS `restricted` Instead of Just Kyverno?

Both are needed — **defence-in-depth**:
- **PSS** is built into Kubernetes (no extra installation), acts as a safety net even if Kyverno is down.
- **Kyverno** provides richer rules (image tag format, probe existence) that PSS can't express.
- If Kyverno's webhook fails, PSS still blocks root/privileged pods.

---

## File Structure

```
task-1/ledger-api-assignment/
├── README.md                           ← This file
├── architecture.svg                    ← Architecture diagram
├── app/
│   ├── Dockerfile                      ← Multi-stage, non-root, pinned base
│   ├── app.py                          ← Flask API (deliberately vulnerable)
│   └── requirements.txt                ← Pinned dependencies
├── deploy/
│   ├── namespace.yaml                  ← PSS restricted enforce/audit/warn
│   ├── deployment.yaml                 ← Hardened deployment manifest
│   ├── neighbour.yaml                  ← Reporting service (same hardening)
│   ├── service.yaml                    ← ClusterIP service
│   ├── serviceaccounts.yaml            ← Dedicated SAs (no automount)
│   ├── configmap.yaml                  ← Non-sensitive configuration
│   ├── ingress.yaml                    ← NGINX Ingress
│   ├── hpa.yaml                        ← Horizontal Pod Autoscaler
│   ├── kind-config.yaml                ← Kind cluster configuration
│   ├── kustomization.yaml              ← Kustomize base
│   ├── policies/                       ← Kyverno policies
│   │   ├── disallow-root.yaml
│   │   ├── disallow-latest-tag.yaml
│   │   ├── require-probes.yaml
│   │   └── require-requests-limits.yaml
│   ├── rbac/                           ← RBAC roles/bindings
│   ├── secrets/                        ← Sealed Secrets
│   ├── scripts/                        ← Setup & demo automation
│   └── evidence/                       ← Evidence collection guide
└── local-demo/                         ← Kustomize overlay for local testing
```

---

## How to Run

```bash
# 1. Create the Kind cluster
cd task-1/ledger-api-assignment/deploy
./scripts/setup-cluster.sh

# 2. Run the full demo (build, deploy, verify)
./scripts/demo.sh

# 3. Verify Kyverno blocks insecure pods
kubectl run test-root --image=nginx:latest -n payments
# Expected: blocked by disallow-root + disallow-latest-tag policies
```

---

## Evidence (Screenshots)

> **Instructions:** Place your screenshots in the `images/` folder at the repo root, then uncomment and update the paths below.

<!-- 
To add a screenshot, use this format:
![Description](../../images/your-screenshot-name.png)

The ../../images/ path goes up from task-1/ledger-api-assignment/ to the repo root images/ folder.
-->

### 1. Pods Running with Hardened Security Context
<!-- ![Hardened pods](../../images/REPLACE_WITH_YOUR_SCREENSHOT.png) -->

### 2. Kyverno Blocking Root Container
<!-- ![Kyverno blocks root](../../images/REPLACE_WITH_YOUR_SCREENSHOT.png) -->

### 3. Kyverno Blocking `:latest` Tag
<!-- ![Kyverno blocks latest](../../images/REPLACE_WITH_YOUR_SCREENSHOT.png) -->

### 4. PSS Restricted Namespace Labels
<!-- ![PSS restricted](../../images/REPLACE_WITH_YOUR_SCREENSHOT.png) -->

### 5. SealedSecret (Encrypted in Git)
<!-- ![SealedSecret](../../images/REPLACE_WITH_YOUR_SCREENSHOT.png) -->

---

## Deliverable Checklist

- [x] Hardened, multi-stage non-root Dockerfile with pinned base image
- [x] Hardened ledger-api and reporting workload manifests
- [x] Pod Security Standards `restricted` (enforce/audit/warn)
- [x] Sealed Secrets — no plaintext credentials in Git
- [x] Four Kyverno policies (2 enforce, 2 audit)
- [x] RBAC: developer, operator, admin personas
- [x] Kind cluster setup + end-to-end demo scripts
- [x] Architecture diagram and documentation
