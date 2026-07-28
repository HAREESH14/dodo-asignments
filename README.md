# Dodo Payments — Security & DevOps Engineer Technical Assessment

This repository contains a complete, local, free-tier implementation of the four-task technical assessment for the Security & DevOps Engineer role at Dodo Payments.

> **Goal:** Harden the `ledger-api` microservice (PCI DSS scope), secure its delivery pipeline, enforce zero-trust networking with Istio, and perform authorized offensive reconnaissance/penetration testing.

## Repository Layout

```
.
├── .github/workflows/      # GitHub Actions secure CI/CD pipeline
├── task-1/                 # Deploy & harden the workload
├── task-2/                 # Secure CI/CD pipeline & supply chain
├── task-3/                 # Service mesh & zero-trust (Istio)
├── task-4/                 # Reconnaissance & penetration testing
└── README.md               # This file
```

## Tooling Choices

| Layer | Tool | Why |
|---|---|---|
| Local Kubernetes | [kind](https://kind.sigs.k8s.io/) | Free, reproducible, lightweight, works well with Istio |
| Secrets | [Sealed Secrets](https://sealed-secrets.netlify.app/) | Easy CLI, no external secret store needed |
| Admission | [Kyverno](https://kyverno.io/) | Native Kubernetes YAML policies, beginner-friendly |
| CI/CD | GitHub Actions + GHCR | Required by assignment; free tier |
| Image signing | [Cosign](https://docs.sigstore.dev/) keyless | Matches bonus; no key management |
| GitOps | [Argo CD](https://argo-cd.readthedocs.io/) | UI-friendly drift detection/self-heal demos |
| Service mesh | [Istio](https://istio.io/) | Explicitly required |
| Offensive tools | subfinder, amass, httpx, whatweb, testssl.sh, ffuf, sqlmap, Burp/ZAP, nuclei | Free, industry-standard |

## Quick Start

1. **Install prerequisites** (see [task-1/README.md](task-1/README.md)):
   - Docker, kind, kubectl, helm, istioctl, kubeseal
2. **Create the local cluster:**
   ```bash
   kind create cluster --name dodo --config task-1/kind-config.yaml
   ```
3. **Deploy Task 1:**
   ```bash
   kubectl apply -f task-1/
   ```
4. **Install Kyverno, Sealed Secrets, Argo CD, Istio** as described in each task README.
5. **Push to GitHub** to trigger the Task 2 pipeline.

## Evidence

Each task directory contains a `README.md` with screenshots / terminal output / commands showing the controls working.

## Scope Reminder

- **Active attacks are only permitted against the local bundled vulnerable app** in Task 4B.
- **Task 4A against `dodopayments.tech` is passive reconnaissance only** (DNS, certificate transparency, HTTP banners, TLS posture). No fuzzing, exploitation, DoS, or automated scanners against production hosts.

## Author

Candidate submission for Dodo Payments — Security & DevOps Engineer.
