# Artifact Pipeline Runbook

## Overview

The FinCorp artifact pipeline ensures every container image is:
- **Built reproducibly** from a pinned, audited dependency set
- **Tagged immutably** — the same tag always refers to the same image
- **Scanned automatically** for OS and application CVEs on every push
- **Gated** — any HIGH or CRITICAL vulnerability blocks deployment

---

## Pipeline Stages

```
Git Push
  │
  ├─ [Job 1] Lint & Test ─────────────────────────────────────────────┐
  │    • Authenticate to CodeArtifact (12h token)                     │
  │    • Configure pip → CodeArtifact pip proxy                       │
  │    • pip install -r requirements.txt (all traffic via CodeArtifact)│
  │    • ruff check (linting)                                          │
  │    • pytest (unit tests)                                           │
  │                                                                    │
  ├─ [Job 2] Build & Push ─────────────────────────────────────────── │ (needs Job 1)
  │    • OIDC auth to AWS (no stored keys)                            │
  │    • docker login to ECR                                           │
  │    • Authenticate to CodeArtifact (pip for Docker build)          │
  │    • docker build --no-cache (multi-stage, hardened)              │
  │    • docker push → ECR with tag: sha-<full-git-sha>               │
  │      └─ ECR rejects if tag already exists (Tag Immutability)      │
  │                                                                    │
  └─ [Job 3] CVE Gate ─────────────────────────────────────────────── │ (needs Job 2)
       • Poll ECR until scan status = COMPLETE (up to 10 min)         │
       • check-ecr-scan.sh queries findingSeverityCounts              │
       • CRITICAL > 0 or HIGH > 0 → exit 1, pipeline FAILS           │
       • CLEAN → exit 0, pipeline PASSES                              │
```

---

## GitHub Repository Secrets

Before the pipeline can run, configure these secrets in GitHub → Settings → Secrets:

| Secret | Description | How to get |
|--------|-------------|------------|
| `AWS_CICD_ROLE_ARN` | ARN of the GitHub Actions OIDC role | `terraform output cicd_role_arn` |
| `CODEARTIFACT_DOMAIN` | CodeArtifact domain name | `terraform output codeartifact_domain` |
| `CODEARTIFACT_DOMAIN_OWNER` | AWS account ID | `terraform output codeartifact_domain_owner` |
| `CODEARTIFACT_PIP_REPO` | pip repository name | `terraform output codeartifact_pip_repo` |

---

## CodeArtifact Proxy Setup

### How it works

Every `pip install` in the pipeline goes through CodeArtifact, not directly to PyPI:

```
GitHub Actions runner
  │
  ├─ aws codeartifact get-authorization-token  → short-lived token (12h)
  ├─ pip config set global.index-url https://aws:<TOKEN>@<ENDPOINT>/simple/
  └─ pip install fastapi uvicorn ...
       │
       └─► CodeArtifact fincorp-pip repo
             ├─ Package cached? → serve from cache instantly
             └─ Not cached? → fetch from PyPI, cache, serve
```

### Benefits

1. **Auditability** — every package download is logged in CodeArtifact
2. **Availability** — cached packages survive PyPI outages
3. **Control** — organization can block specific packages or versions
4. **Speed** — cache hits avoid internet round-trips

### Configure locally

```bash
export CODEARTIFACT_DOMAIN="fincorp"
export CODEARTIFACT_DOMAIN_OWNER="123456789012"   # your AWS account ID
export CODEARTIFACT_NPM_REPO="fincorp-npm"
export CODEARTIFACT_PIP_REPO="fincorp-pip"
export AWS_REGION="us-east-1"

./scripts/configure-codeartifact.sh
```

---

## ECR Tag Immutability

### What it does

With `image_tag_mutability = "IMMUTABLE"` set on the ECR repository:

```bash
# First push — succeeds
docker push 123456789012.dkr.ecr.us-east-1.amazonaws.com/fincorp-api:sha-abc123

# Re-push with same tag — REJECTED by ECR
docker push 123456789012.dkr.ecr.us-east-1.amazonaws.com/fincorp-api:sha-abc123
# Error: ImageTagAlreadyExistsException
```

### Tagging strategy

| Tag format | Example | Use |
|------------|---------|-----|
| `sha-<full-sha>` | `sha-a1b2c3d4e5f6...` | Immutable reference (used by pipeline) |
| `latest` | `latest` | **Not used** — ambiguous, mutable |

The pipeline always tags with the full Git SHA prefix. This guarantees:
- The image deployed in staging is **byte-for-byte identical** to what was tested in CI
- No silent overwrite of existing images

---

## CVE Gate Logic

The `scripts/check-ecr-scan.sh` script implements the gate:

```bash
# Failure condition
if [[ "$CRITICAL" -gt 0 || "$HIGH" -gt 0 ]]; then
  echo "PIPELINE GATE: FAILED"
  exit 1
fi
```

### When the gate fails

1. Pipeline job `cve-gate` exits with code 1
2. GitHub Actions marks the workflow run as **FAILED** (red ✗)
3. The image is in ECR but **not tagged for deployment** — no deploy job runs
4. The scan findings table is printed in the job log for developer review

### Remediating CVEs

1. Identify the vulnerable package from the scan output in the job log
2. Update `app/requirements.txt` or the base image in `app/Dockerfile`
3. Push a new commit — this triggers a new build with a new SHA tag
4. The new image is scanned independently

---

## Terraform Infrastructure

### Deploy

```bash
cd infrastructure/terraform/environments/prod
cp terraform.tfvars.example terraform.tfvars
# Fill in terraform.tfvars

terraform init
terraform plan -out=tfplan
terraform apply tfplan
```

### Key resources created

| Resource | Details |
|----------|---------|
| `aws_ecr_repository.fincorp-api` | Tag immutability ON, scan on push ON |
| `aws_codeartifact_domain.fincorp` | KMS-encrypted CodeArtifact domain |
| `aws_codeartifact_repository.fincorp-npm` | npm proxy → npmjs.com |
| `aws_codeartifact_repository.fincorp-pip` | pip proxy → PyPI |
| `aws_iam_role.github_actions_cicd` | OIDC role (no static keys) |

---

## Troubleshooting

### Pipeline fails with "ImageTagAlreadyExistsException"

The same Git SHA was pushed twice. This should not happen in normal workflow — investigate if commits were force-pushed.

### Pipeline fails at "Wait for ECR scan"

ECR Enhanced Scanning (Amazon Inspector) must be enabled in your account. Navigate to AWS Console → ECR → Private Registry → Scanning → Enable Enhanced Scanning.

### pip install fails in CI

Verify the OIDC role has `codeartifact:GetAuthorizationToken` and `sts:GetServiceBearerToken` permissions. Check that `CODEARTIFACT_DOMAIN` and `CODEARTIFACT_DOMAIN_OWNER` secrets are set correctly.
