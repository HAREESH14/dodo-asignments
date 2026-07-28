# Security Gate Fail Policies

> Every gate in the pipeline has an explicit pass/fail policy. No gate relies on
> "someone will notice" — enforcement is automated and documented.

---

## Policy Summary

| Gate | Tool | Fail Policy | Exit Code | Rationale |
|------|------|-------------|-----------|-----------|
| **SAST** | Semgrep | ⚠️ **Warn** (non-blocking) | `continue-on-error: true` | False-positive rate on intentionally-vulnerable code (app.py is kept as-is for Task 4 pentest). Findings surface in PR review via SARIF. |
| **Secrets scan** | Gitleaks | 🛑 **Hard block** | `exit-code: 1` | Any leaked secret (API key, password, token) is an immediate breach for a payments company. Zero tolerance. |
| **Dependency CVE (CRITICAL)** | Trivy FS | 🛑 **Hard block** | `exit-code: 1` | Known exploitable CVEs in dependencies must not ship. CRITICAL = actively exploited or trivially exploitable. |
| **Dependency CVE (HIGH, no fix)** | Trivy FS | ⚠️ **Warn** + tracking issue | Via `.trivyignore` | Cannot block if no upstream fix exists. Exception documented in `.trivyignore` with expiry date and linked issue. |
| **Image CVE scan** | Trivy Image | 🛑 **Hard block** | `exit-code: 1` | Runtime image must be clean — this is the final binary that runs in production. |
| **Image signing** | Cosign (keyless) | 🛑 **Hard block** | Pipeline fails if sign fails | Unsigned images are never deployed. ArgoCD + Kyverno enforce signed-image-only admission. |
| **Provenance attestation** | GitHub Attestations | 🛑 **Hard block** | Pipeline fails if attestation fails | SLSA provenance links each image to its exact source commit, build workflow, and builder identity. |

---

## Detailed Gate Policies

### 1. SAST — Semgrep (Warn)

**Why warn, not block?**

Semgrep's rulesets (`p/python`, `p/flask`, `p/owasp-top-ten`, `p/security-audit`) are
broad by design. In this project, `app.py` contains **intentional vulnerabilities**
(SSRF, YAML RCE, PAN exposure) that are the subject of Task 4's penetration test.
Blocking on these findings would make the pipeline permanently red.

**How findings are handled:**
- All findings are uploaded as SARIF to the GitHub **Security tab**
- Developers see findings inline in PRs via GitHub's code scanning alerts
- Real bugs are triaged and fixed; intentional vulns are marked as "won't fix" with justification

**Promotion path:** Once app.py is remediated (post-assessment), this gate is
promoted to **Hard block** with a tuned Semgrep config that excludes test/demo code.

### 2. Secrets Scan — Gitleaks (Hard Block)

**Why hard block?**

For a payments processor, a single committed API key (`sk_live_*`, database password)
is a regulatory incident. Gitleaks scans the **full git history** (`fetch-depth: 0`)
to catch secrets that were committed and then "deleted" (they're still in history).

**Handling legitimate secrets patterns:**
- Create a `.gitleaksignore` for known false positives (e.g., example keys in docs)
- Use `# gitleaks:allow` inline comments for intentional test fixtures
- All exceptions must be reviewed and approved by a security lead

### 3. Dependency CVE Scan — Trivy FS (Hard Block on CRITICAL)

**Why hard block on CRITICAL, warn on HIGH-without-fix?**

- **CRITICAL** CVEs have known exploits, often trivial to weaponize. No excuse to ship.
- **HIGH** CVEs *with a fix available* → also hard-blocked (update your deps).
- **HIGH** CVEs *without a fix* → cannot block the pipeline forever. These are:
  1. Added to `.trivyignore` with a 90-day expiry
  2. Tracked in a GitHub issue linking to the upstream CVE
  3. Mitigated with compensating controls (WAF rules, NetworkPolicy, etc.)
  4. Re-evaluated when the expiry hits

### 4. Image CVE Scan — Trivy Image (Hard Block)

**Why scan the image separately from the filesystem?**

The FS scan catches dependency CVEs. The image scan catches OS-package CVEs
in the base image (`python:3.12-slim-bookworm`). A clean `requirements.txt` doesn't
help if the base image ships a vulnerable `openssl` or `glibc`.

**Strategy for base image CVEs:**
1. Pin base image to digest (done in Dockerfile)
2. Rebuild regularly to pick up OS security patches
3. If base image has unfixable CVEs, evaluate distroless alternatives

### 5. Image Signing — Cosign Keyless (Hard Block)

**Why keyless over key-pair?**

- **No key management** — no secret key to rotate, back up, or accidentally leak
- **Transparency** — signature is tied to the GitHub OIDC identity (repo + workflow)
- **Verification** — anyone can verify the signature against Sigstore's public transparency log

**Downstream enforcement:**
- ArgoCD only deploys images with verified Cosign signatures
- Kyverno admission policy rejects unsigned images at the cluster level

### 6. SLSA Provenance Attestation (Hard Block)

Uses `actions/attest-build-provenance@v2` to generate a signed, in-toto attestation
that links each image digest to:
- The exact source commit
- The workflow file that built it
- The builder identity (GitHub Actions)
- Build timestamps

This enables consumers to verify not just *who signed* the image, but *how it was built*.

---

## Handling a CVE With No Fix Yet

When Trivy reports a HIGH CVE with no upstream fix:

```
1. CREATE a GitHub issue:
   Title: "CVE-YYYY-NNNNN: [package] — no fix available"
   Body: CVE details, affected version, impact analysis, compensating controls

2. ADD to .trivyignore:
   CVE-YYYY-NNNNN  # expires: <90 days from now> | issue: #NN | <brief rationale>

3. IMPLEMENT compensating controls:
   - NetworkPolicy restricting access to the affected component
   - WAF rule if the CVE is network-exploitable
   - Runtime AppArmor/seccomp profile limiting syscalls

4. SET a calendar reminder to re-evaluate at expiry

5. When upstream fix is available:
   - Update the dependency
   - Remove the .trivyignore entry
   - Close the tracking issue
```

---

## SARIF Integration

All scanner results are uploaded as SARIF to GitHub's Security tab:

| Scanner | SARIF Category | Visible In |
|---------|---------------|------------|
| Semgrep | `semgrep` | Security → Code scanning alerts |
| Gitleaks | `gitleaks` | Security → Code scanning alerts |
| Trivy FS | `trivy-fs` | Security → Code scanning alerts |
| Trivy Image | `trivy-image` | Security → Code scanning alerts |

This means:
- All findings are **centralized** in one place (GitHub Security tab)
- Developers see **inline annotations** in PR diffs
- Security team can **filter by tool, severity, and state**
- Findings are **tracked across runs** (new, fixed, reopened)
