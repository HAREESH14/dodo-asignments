# Task 1 — Harden the ledger-api workload

This is the Task 1 implementation from `master_plan.md`. It changes the
deliberately insecure starter deployment into a restricted Kubernetes workload
with admission controls, least-privilege identities, an encrypted-secret
workflow, and a repeatable local demo.

![Task 1 architecture](architecture.svg)

## What changed and why

| Area | Control | Reason |
| --- | --- | --- |
| Container image | Python 3.12 multi-stage build; pinned base digest; UID/GID 10001 | Removes the EOL base and prevents default-root execution. |
| Ledger workload | Read-only root filesystem, dropped capabilities, RuntimeDefault seccomp, limits, probes | Limits container-escape impact and makes failures observable. |
| Reporting workload | Same non-root, immutable-filesystem baseline | A helper workload is still attack surface. |
| Namespace | Pod Security Standards `restricted` in enforce/audit/warn modes | Stops insecure pods before they run. |
| Secrets | Sealed Secrets workflow; no cleartext secret stored | Values are encrypted to a controller public key. |
| Policy | Four Kyverno ClusterPolicies | Enforces no root and no latest/tagless image; audits probes and resources. |
| RBAC | Developer, operator, and admin groups bound only where needed | Separates read-only, operations, and secrets/policy administration. |

The production base deployment deliberately requires the real, signed image
digest from CI. Replace its all-zero digest before applying `deploy/` to a
production-like cluster. The local overlay uses the short-lived
`ledger-api:task1` image loaded into kind; it is not a production input.

## Run locally

Use Git Bash or WSL on Windows. You need Docker Desktop, `kind`, `kubectl`,
and a free local Kubernetes environment. `kubeseal` is required only when
replacing the empty bootstrap secret with real encrypted values.

```sh
cd deploy
chmod +x scripts/*.sh
./scripts/setup-cluster.sh
./scripts/demo.sh
```

The setup script installs Sealed Secrets, Kyverno, and ingress NGINX before
workloads. The demo builds the local image, loads it into kind, applies the
local overlay, waits for both deployments, prints hardened pod settings, and
proves that Kyverno rejects `nginx:latest`.

To introduce real local secrets without creating a plaintext file:

```sh
cd deploy
./scripts/create-sealed-secret.sh
kubectl apply -k ../local-demo
```

Do not commit terminal screenshots containing secret input or unsealed Secret
manifests. The committed bootstrap SealedSecret is intentionally empty and
creates an empty Secret only for the health-demo path.

## Validate before applying

```sh
kubectl kustomize deploy > /tmp/task1-rendered.yaml
kubectl apply --dry-run=client -k deploy
```

After the cluster demo, save the genuine outputs described in
[`deploy/evidence/README.md`](deploy/evidence/README.md). They are intentionally
not pre-created: evidence must reflect your actual cluster and policy version.

## Deliverable status

- [x] Hardened, multi-stage non-root Dockerfile with a pinned base image
- [x] Hardened ledger and reporting workload manifests
- [x] Sealed Secrets manifest and safe runtime sealing workflow
- [x] Four Kyverno policies
- [x] Developer, operator, and admin RBAC personas
- [x] Restricted Pod Security Standards namespace and ingress
- [x] kind setup and end-to-end demo scripts
- [x] Architecture diagram and Task 1 documentation
- [ ] Runtime screenshots — generate with `scripts/demo.sh`
