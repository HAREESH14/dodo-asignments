# Workload Certificate Issuance, Rotation & Trust Root

## How Istio Issues Workload Certificates

Istio uses a **SPIFFE**-based identity model. Every workload in the mesh receives
a short-lived X.509 certificate that encodes its identity as a SPIFFE URI:

```
spiffe://cluster.local/ns/<namespace>/sa/<service-account>
```

### Certificate Lifecycle

```
┌──────────────┐    1. CSR     ┌──────────────┐    2. Sign    ┌──────────────┐
│   Envoy      │──────────────►│    istiod     │─────────────►│   CA (built  │
│   sidecar    │◄──────────────│  (Pilot/CA)   │◄─────────────│   -in or     │
│   (istio-    │   3. Signed   │              │   Signed cert │   external)  │
│   proxy)     │      cert     │              │               │              │
└──────────────┘               └──────────────┘               └──────────────┘
```

1. **Bootstrap**: When a pod starts, the Istio sidecar (Envoy) generates a private key
   and sends a **Certificate Signing Request (CSR)** to `istiod` via the **SDS (Secret
   Discovery Service)** API over a secure gRPC channel.

2. **Identity Verification**: `istiod` verifies the pod's identity by checking the
   Kubernetes ServiceAccount token (bound to the pod). The SA token is projected into
   the pod as a volume mount and used for authentication.

3. **Certificate Issuance**: `istiod`'s built-in CA signs the CSR and returns a
   short-lived X.509 certificate containing:
   - **Subject Alternative Name (SAN)**: `spiffe://cluster.local/ns/payments/sa/ledger-api`
   - **Validity**: 24 hours by default (configurable)
   - **Key usage**: Digital signature, key encipherment

4. **mTLS Handshake**: When two pods communicate, their Envoy sidecars perform a mutual
   TLS handshake. Each side presents its SPIFFE certificate. The peer validates:
   - The certificate is signed by the trusted CA (istiod)
   - The SPIFFE URI matches the expected workload identity
   - The certificate is not expired

## Automatic Rotation

| Parameter | Default | Configurable |
|-----------|---------|:------------:|
| Certificate TTL | 24 hours | ✅ `--set values.pilot.env.DEFAULT_WORKLOAD_CERT_TTL` |
| Rotation trigger | ~12 hours (50% of TTL) | ✅ |
| Grace period | ~1 hour before expiry | ✅ |

Rotation is **automatic and zero-downtime**:
1. At ~50% of the TTL, Envoy generates a new private key and CSR.
2. `istiod` signs and returns the new certificate.
3. Envoy atomically swaps the old certificate for the new one.
4. Active mTLS connections continue on the old cert; new connections use the new cert.
5. No pod restart required.

## Trust Root (Root CA)

```
┌─────────────────────────────────────────┐
│         Trust Root (Root CA)            │
│  Self-signed root certificate stored    │
│  as a K8s Secret in istio-system:       │
│    istio-ca-secret                      │
│                                         │
│  Contains:                              │
│  - ca-cert.pem   (root certificate)     │
│  - ca-key.pem    (root private key)     │
│  - cert-chain.pem (certificate chain)   │
│  - root-cert.pem  (root cert)           │
└────────────────┬────────────────────────┘
                 │ signs
       ┌─────────▼─────────┐
       │    istiod CA       │
       │  (Intermediate)    │
       │  Signs workload    │
       │  certificates      │
       └────────┬──────────┘
                │ signs
    ┌───────────┼───────────┐
    ▼           ▼           ▼
┌────────┐ ┌────────┐ ┌────────┐
│ledger  │ │report  │ │ingress │
│-api    │ │-ing    │ │gateway │
│cert    │ │cert    │ │cert    │
└────────┘ └────────┘ └────────┘
```

- **Default**: `istiod` generates a **self-signed root CA** at startup and stores it
  in the `istio-ca-secret` Kubernetes Secret in `istio-system`.
- **Production**: You can plug in your own root CA (e.g., from Vault, AWS ACM PCA,
  or an enterprise PKI) by providing the root cert/key before installing Istio.
- **Multi-cluster**: The same root CA must be shared across clusters for cross-cluster
  mTLS to work.

## Inspecting Certificates

```bash
# View a workload's certificate (SPIFFE identity)
istioctl proxy-config secret <pod-name> -n payments -o json

# Check mTLS status between services
istioctl x describe pod <pod-name> -n payments

# Verify the root CA
kubectl get secret istio-ca-secret -n istio-system -o jsonpath='{.data.ca-cert\.pem}' | base64 -d | openssl x509 -text -noout
```

## Why This Matters for PCI DSS

| PCI DSS Requirement | How Istio Satisfies It |
|---------------------|----------------------|
| **Req 4.1**: Encrypt cardholder data in transit | mTLS encrypts all service-to-service traffic |
| **Req 7.1**: Limit access by business need-to-know | AuthorizationPolicy keyed on SPIFFE identity |
| **Req 8.2**: Strong cryptographic authentication | X.509 certificates with automatic rotation |
| **Req 10.1**: Audit trail | Envoy access logs + Istio telemetry |
