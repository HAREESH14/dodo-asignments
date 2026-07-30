# Task 3 — Service Mesh & Zero-Trust Networking (Istio)

> **Objective:** Build a service mesh and enforce identity-based zero-trust between services. No pod trusts another pod by default — access is granted only by cryptographic identity (SPIFFE), not by IP address.

---

## Architecture

```
┌────────────────────────────────────────────────────────────────────────────┐
│                    Istio Service Mesh (mTLS STRICT)                        │
│                                                                            │
│  ┌──── istio-system ──────────────────────────────────────────────────┐   │
│  │  istiod (CA)  ·  ingress-gw  ·  egress-gw  ·  CNI DaemonSet     │   │
│  │  Issues SPIFFE certs  ·  Rotates every 24h  ·  No app changes    │   │
│  └────────────────────────────────────────────────────────────────────┘   │
│                                                                            │
│  ┌──── payments namespace (Cardholder Data Environment) ─────────────┐   │
│  │                                                                    │   │
│  │  Namespace labels:                                                │   │
│  │  • istio-injection: enabled (automatic sidecar)                   │   │
│  │  • pod-security: baseline (enforce) / restricted (audit+warn)     │   │
│  │                                                                    │   │
│  │  ┌─────────────┐    mTLS + SPIFFE     ┌─────────────┐            │   │
│  │  │ ledger-api  │◄════════════════════►│  reporting  │            │   │
│  │  │ (2/2 pods)  │    ✅ 200 OK         │ (2/2 pods)  │            │   │
│  │  │ SA: ledger  │    Identity:          │ SA: report  │            │   │
│  │  │    -api     │    spiffe://cluster   │    -ing     │            │   │
│  │  └──────┬──────┘    .local/ns/pay/     └─────────────┘            │   │
│  │         │            sa/reporting                                  │   │
│  │         │                                                          │   │
│  │         │ ❌ 403 RBAC: access denied                              │   │
│  │  ┌──────┴──────┐                                                  │   │
│  │  │  attacker   │  Identity: spiffe://cluster.local/ns/pay/       │   │
│  │  │ (2/2 pods)  │  sa/attacker  ← NOT in AuthorizationPolicy      │   │
│  │  │ SA: attacker│                                                  │   │
│  │  └─────────────┘                                                  │   │
│  │                                                                    │   │
│  │  ❌ Connection Reset (exit code 56)                               │   │
│  │  ┌─────────────┐                                                  │   │
│  │  │ plaintext   │  No sidecar → no certificate → mTLS STRICT     │   │
│  │  │ test pod    │  refuses the connection entirely                 │   │
│  │  │ (default ns)│                                                  │   │
│  │  └─────────────┘                                                  │   │
│  └────────────────────────────────────────────────────────────────────┘   │
│                                                                            │
│  ┌──── Kubernetes NetworkPolicy (L3/L4 defence-in-depth) ────────────┐   │
│  │  Default-deny ingress + egress                                     │   │
│  │  Explicit allows: reporting→ledger:8080, DNS:53, istiod:15012     │   │
│  └────────────────────────────────────────────────────────────────────┘   │
└────────────────────────────────────────────────────────────────────────────┘
```

---

## The Three Security Layers

### Layer 1: mTLS STRICT — "Show Your Certificate"

Every pod gets an automatic X.509 certificate with a SPIFFE identity:
```
spiffe://cluster.local/ns/payments/sa/reporting
```

- **Mesh-wide** `PeerAuthentication` set to `STRICT` — no plaintext communication allowed
- **Namespace-level** policy also applied for defence-in-depth
- Certificates rotate automatically every 24 hours — no app code changes needed
- See [certificates.md](certificates.md) for the full certificate lifecycle explanation

### Layer 2: AuthorizationPolicy — "Are You Allowed?"

Identity-based access control using SPIFFE principals (not IP addresses):

| Source | Target | Result | Reason |
|--------|--------|--------|--------|
| `sa/reporting` | `ledger-api` `/health` | ✅ 200 OK | Principal listed in ALLOW policy |
| `sa/attacker` | `ledger-api` `/health` | ❌ 403 Forbidden | Principal NOT listed — default-deny blocks |
| Plaintext pod (no cert) | `ledger-api` | ❌ Connection Reset | No valid mTLS certificate — STRICT rejects |

### Layer 3: NetworkPolicy — "Physical Walls"

Kubernetes L3/L4 segmentation underneath Istio:
- **Default-deny** all ingress and egress in `payments` namespace
- Explicit allows only for: `reporting→ledger-api:8080`, DNS (UDP 53), Istio control plane

---

## Why Both Istio AND NetworkPolicy? (Defence-in-Depth)

| Attack Scenario | NetworkPolicy Stops It? | Istio Stops It? |
|----------------|:-----------------------:|:---------------:|
| Pod talks before sidecar is ready (race condition) | ✅ Yes | ❌ No |
| UDP-based data exfiltration (DNS tunneling) | ✅ Yes | ❌ No (TCP/HTTP only) |
| Compromised pod calls external C2 server | ✅ Yes (egress denied) | ❌ No (external = out of mesh) |
| Pod with valid cert calls wrong endpoint | ❌ No | ✅ Yes (path/method check) |
| Pod spoofs IP to look like reporting | ❌ Maybe not | ✅ Yes (certificate ≠ IP) |
| Someone disables Istio sidecar injection | ❌ Still blocks at L3/L4 | ❌ No sidecar = no enforcement |

**Neither layer alone is sufficient.** Together they cover each other's gaps.

---

## Design Decisions & Trade-Offs

### Why Istio CNI Plugin Over Default Init Container?

| Factor | CNI Plugin (Chose ✅) | Init Container |
|--------|----------------------|----------------|
| PSS compatibility | Works with `baseline` | Requires `privileged` (needs NET_ADMIN + root) |
| Security | Network setup at node level | Pod-level root access |
| Startup overhead | None per pod | Adds init container to every pod |

**Trade-off:** CNI plugin runs as a DaemonSet on every node (small resource overhead), but eliminates the need for any elevated privileges in the pod itself.

### Why PSS Baseline (Not Restricted) for Istio?

The Istio sidecar (Envoy) requires certain capabilities that PSS `restricted` blocks. Our solution:
- **Enforce:** `baseline` — allows Istio sidecars to run
- **Audit + Warn:** `restricted` — logs any deviation so we can track it
- This is the Istio project's recommended approach

### Why Default-Deny AuthorizationPolicy (Not Custom Action)?

An empty `AuthorizationPolicy` spec in Istio means "deny all traffic not explicitly allowed." This is the simplest, most secure starting point — whitelist-only approach.

---

## PCI DSS Mapping

The `payments` namespace is the **Cardholder Data Environment (CDE)**:

| PCI DSS Requirement | How We Satisfy It |
|---------------------|-------------------|
| **Req 1.3** — Network segmentation | NetworkPolicy default-deny isolates CDE from non-payment workloads |
| **Req 4.1** — Encrypt data in transit | mTLS STRICT encrypts all service-to-service traffic automatically |
| **Req 7.1** — Least-privilege access | AuthorizationPolicy allows only `reporting` SA to access `ledger-api` |
| **Req 8.2** — Strong authentication | SPIFFE X.509 certificates (auto-rotated every 24h) — cryptographic identity |
| **Req 10.1** — Audit trail | Envoy access logs + Istio telemetry capture all service-to-service calls |

---

## File Structure

```
task-3/ledger-api-assignment/
├── README.md                           ← This file
├── certificates.md                     ← Workload certificate lifecycle explanation
├── deploy/
│   ├── namespace.yaml                  ← payments NS with istio-injection: enabled
│   ├── deployment.yaml                 ← ledger-api with sidecar annotation
│   ├── neighbour.yaml                  ← reporting service (authorised caller)
│   ├── service.yaml                    ← ledger-api ClusterIP
│   ├── reporting-service.yaml          ← reporting ClusterIP
│   ├── serviceaccounts.yaml            ← ledger-api, reporting, attacker SAs
│   ├── configmap.yaml                  ← App config
│   └── attacker-pod.yaml              ← Unauthorised pod (testing identity-based denial)
├── istio/
│   ├── install.sh                      ← Istio installation helper
│   ├── peer-authentication.yaml        ← mTLS STRICT (mesh-wide + namespace)
│   ├── authorization-policies.yaml     ← Default-deny + SPIFFE-identity allows
│   ├── gateway.yaml                    ← Ingress Gateway with TLS
│   ├── virtual-service.yaml            ← Routing + canary weights (90/10)
│   └── destination-rule.yaml           ← Subsets + mTLS origination
├── network-policies/
│   ├── default-deny.yaml               ← Block ALL ingress + egress
│   └── allow-rules.yaml                ← DNS, Istio, reporting→ledger-api
└── scripts/
    ├── setup.sh                        ← Full automated setup
    ├── demo-mtls.sh                    ← Prove mTLS STRICT enforcement
    ├── demo-authz.sh                   ← Prove identity-based authz (attacker blocked)
    └── demo-network-policy.sh          ← Prove NetworkPolicy enforcement
```

---

## How to Run

```bash
# 1. Install Istio with CNI plugin (compatible with PSS)
istioctl install --set profile=demo \
  --set components.cni.enabled=true \
  --set values.cni.cniBinDir=/opt/cni/bin \
  --set values.cni.cniConfDir=/etc/cni/net.d -y

# 2. Label namespace for sidecar injection
kubectl label namespace payments istio-injection=enabled --overwrite

# 3. Restart pods to inject sidecars (watch for 2/2 READY)
kubectl rollout restart deployment -n payments
kubectl get pods -n payments  # Should show 2/2

# 4. Apply security policies
kubectl apply -f istio/peer-authentication.yaml
kubectl apply -f istio/authorization-policies.yaml
kubectl apply -f istio/destination-rule.yaml
kubectl apply -f network-policies/

# 5. Deploy attacker pod for testing
kubectl apply -f deploy/attacker-pod.yaml

# 6. Verify
kubectl exec deployment/reporting -c client -n payments -- \
  curl -i -s http://ledger-api.payments.svc.cluster.local:8080/health
# Expected: HTTP 200 OK ✅

kubectl exec deployment/attacker -c attacker -n payments -- \
  curl -i -s http://ledger-api.payments.svc.cluster.local:8080/health
# Expected: HTTP 403 RBAC: access denied ❌
```

---

## Evidence (Screenshots)

> **Instructions:** Place your screenshots in the `images/` folder at the repo root, then uncomment and update the paths below.

<!-- 
To add a screenshot, use this format:
![Description](../../images/your-screenshot-name.png)

The ../../images/ path goes up from task-3/ledger-api-assignment/ to the repo root images/ folder.
-->

### 1. All Pods with 2/2 Containers (Sidecar Injected)
<!-- ![Pods 2/2](../../images/REPLACE_WITH_YOUR_SCREENSHOT.png) -->

### 2. PeerAuthentication STRICT Policies
<!-- ![PeerAuth STRICT](../../images/REPLACE_WITH_YOUR_SCREENSHOT.png) -->

### 3. AuthorizationPolicies Listed
<!-- ![AuthzPolicies](../../images/REPLACE_WITH_YOUR_SCREENSHOT.png) -->

### 4. NetworkPolicies Listed
<!-- ![NetworkPolicies](../../images/REPLACE_WITH_YOUR_SCREENSHOT.png) -->

### 5. ✅ Authorised Call — reporting → ledger-api = 200 OK
<!-- ![Authorised 200](../../images/REPLACE_WITH_YOUR_SCREENSHOT.png) -->

### 6. ❌ Unauthorised Call — attacker → ledger-api = 403 Forbidden
<!-- ![Unauthorised 403](../../images/REPLACE_WITH_YOUR_SCREENSHOT.png) -->

### 7. ❌ Plaintext Call — Connection Reset (mTLS Block)
<!-- ![mTLS block](../../images/REPLACE_WITH_YOUR_SCREENSHOT.png) -->

### 8. Workload Certificates (istioctl proxy-config secret)
<!-- ![Workload certs](../../images/REPLACE_WITH_YOUR_SCREENSHOT.png) -->

---

## Deliverable Checklist

- [x] Istio installed with CNI plugin (PSS compatible)
- [x] mTLS STRICT — mesh-wide and namespace-level PeerAuthentication
- [x] AuthorizationPolicy — default-deny + SPIFFE identity-based allows
- [x] NetworkPolicy — default-deny + explicit allow rules (defence-in-depth)
- [x] Attacker pod deployed to prove identity-based blocking
- [x] Certificate lifecycle documentation
- [x] Demo scripts for all three security layers
- [x] **Bonus:** Istio Gateway + VirtualService with canary routing (90/10)
- [x] **Bonus:** DestinationRule with outlier detection
- [x] **Bonus:** PCI DSS CDE mapping
