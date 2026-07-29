# Task 3 — Service Mesh & Zero-Trust (Istio)

> Build a service mesh and enforce identity-based zero-trust between services.

## Architecture

```
                    ┌──────────────────────────────────────────────────────┐
                    │            Istio Service Mesh (mTLS STRICT)         │
                    │                                                      │
  External ──► ┌───────────────┐    mTLS    ┌──────────────┐              │
  Traffic       │ Istio Ingress │───────────►│  ledger-api  │              │
               │   Gateway     │            │  (payments)  │              │
               └───────────────┘            └──────┬───────┘              │
                                                   │ mTLS                 │
                                            ┌──────▼───────┐              │
                                            │  reporting   │              │
                                            │  (payments)  │              │
                                            └──────────────┘              │
                    │                                                      │
                    │  ✗ plaintext denied    ✗ unauthorised SA denied      │
                    └──────────────────────────────────────────────────────┘
                    ┌──────────────────────────────────────────────────────┐
                    │       Kubernetes NetworkPolicy (L3/L4 default-deny) │
                    └──────────────────────────────────────────────────────┘
```

## Directory Layout

```
task-3/ledger-api-assignment/
├── README.md                       ← This file
├── istio/
│   ├── install.sh                  ← Istio install + namespace injection
│   ├── peer-authentication.yaml    ← mTLS STRICT (mesh-wide + namespace)
│   ├── authorization-policies.yaml ← Default-deny + identity-based allows
│   ├── gateway.yaml                ← Istio Ingress Gateway (TLS)
│   ├── virtual-service.yaml        ← Routing + canary weights
│   └── destination-rule.yaml       ← Subsets + mTLS origination
├── network-policies/
│   ├── default-deny.yaml           ← K8s NetworkPolicy default-deny
│   └── allow-rules.yaml            ← Explicit allow rules
├── deploy/
│   ├── namespace.yaml              ← payments namespace with istio injection
│   ├── deployment.yaml             ← ledger-api (Istio sidecar injected)
│   ├── neighbour.yaml              ← reporting service
│   ├── service.yaml                ← ledger-api ClusterIP service
│   ├── reporting-service.yaml      ← reporting ClusterIP service
│   ├── serviceaccounts.yaml        ← SAs for SPIFFE identity
│   ├── configmap.yaml              ← App config
│   └── attacker-pod.yaml           ← Unauthorised pod for testing
├── scripts/
│   ├── setup.sh                    ← Full setup automation
│   ├── demo-mtls.sh                ← Prove mTLS enforcement
│   ├── demo-authz.sh               ← Prove AuthorizationPolicy enforcement
│   └── demo-network-policy.sh      ← Prove NetworkPolicy enforcement
└── certificates.md                 ← Workload certificate explanation
```

## Quick Start

```bash
# 1. Install Istio and configure the mesh
bash task-3/ledger-api-assignment/scripts/setup.sh

# 2. Prove mTLS STRICT enforcement
bash task-3/ledger-api-assignment/scripts/demo-mtls.sh

# 3. Prove AuthorizationPolicy enforcement
bash task-3/ledger-api-assignment/scripts/demo-authz.sh

# 4. Prove NetworkPolicy enforcement
bash task-3/ledger-api-assignment/scripts/demo-network-policy.sh
```

## Design Decisions

### mTLS STRICT
- **Mesh-wide** `PeerAuthentication` set to `STRICT` — no pod can communicate in plaintext.
- Per-namespace policy also applied for defense-in-depth.
- Verified with `istioctl authn tls-check` and by attempting plaintext curl from a non-mesh pod.

### AuthorizationPolicy (Identity-Based)
- **Default-deny**: A blank `AuthorizationPolicy` with no rules blocks all traffic.
- **Explicit allows**: Keyed on `source.principal` (SPIFFE ID: `cluster.local/ns/payments/sa/reporting`) — not IP-based.
- Only `reporting` SA can call `ledger-api`; an `attacker` SA is blocked.

### NetworkPolicy (L3/L4 Defence-in-Depth)
- **Default-deny** ingress and egress for `payments` namespace.
- Explicit allows: `reporting` → `ledger-api` on port 8080, DNS egress on port 53.
- Catches scenarios Istio doesn't: non-TCP protocols, pre-injection traffic, control-plane bypass.

### What Each Layer Catches

| Scenario | NetworkPolicy | Istio mTLS + AuthzPolicy |
|----------|:------------:|:------------------------:|
| L3/L4 IP-based segmentation | ✅ | ❌ |
| Non-TCP (UDP, SCTP) | ✅ | ❌ |
| Traffic before sidecar injection | ✅ | ❌ |
| L7 identity-based authz (SPIFFE) | ❌ | ✅ |
| L7 path/method/header rules | ❌ | ✅ |
| Mutual TLS encryption | ❌ | ✅ |
| Certificate rotation | ❌ | ✅ |

## PCI CDE Scope (Bonus)

The `payments` namespace is the **Cardholder Data Environment (CDE)**:
- Istio mesh boundary = CDE boundary — only mesh-enrolled, mTLS-authenticated services enter.
- NetworkPolicy = network segmentation control (PCI DSS Req. 1.3).
- AuthorizationPolicy = access control based on cryptographic identity (PCI DSS Req. 7).
- mTLS = encryption in transit (PCI DSS Req. 4).
