# Architecture & Design Decisions

## System Overview

The FinCorp "Immutable & Indestructible" pipeline addresses two distinct concerns:

1. **Supply Chain Security** — Every artifact produced is immutable, scanned, and traceable.
2. **Operational Resilience** — The critical database can be restored in a different AWS region within 30 minutes of a failure.

---

## Part 1: Artifact Pipeline

### Technology Choices

| Component | Choice | Rationale |
|-----------|--------|-----------|
| CI/CD Engine | GitHub Actions | Native GitHub integration, rich marketplace, no separate server to manage |
| Container Registry | Amazon ECR | Native AWS integration, tag immutability, built-in scanning via Amazon Inspector |
| Package Proxy | AWS CodeArtifact | Proxies public npm and PyPI registries; caches packages; enables audit trails |
| IaC | Terraform | Declarative, repeatable, state-managed; provider support for all AWS resources used |
| App Runtime | Python / FastAPI | Lightweight, production-grade; demonstrates pip proxy via CodeArtifact |

### Immutability Strategy

```
Developer Push
     │
     ▼
GitHub Actions CI/CD
     │
     ├─► CodeArtifact Token Auth (npm + pip tokens scoped per CI run)
     │
     ├─► docker build --no-cache  (fresh build every time, no layer cache pollution)
     │
     ├─► docker tag  →  SHA-based tag  (e.g., app:sha-a1b2c3d)
     │                  + semantic tag  (e.g., app:1.2.3)
     │
     ├─► docker push  →  ECR (Tag Immutability = ENABLED)
     │                   If tag already exists → ECR REJECTS the push
     │                   Guarantees: same tag = same image, always
     │
     └─► ECR Image Scan  →  Amazon Inspector scans OS packages + app deps
              │
              ├─► HIGH or CRITICAL CVEs? → Pipeline FAILS with exit 1
              │
              └─► CLEAN? → Pipeline PASSES, image available for deploy
```

### CodeArtifact Proxy Flow

```
Build Agent
    │
    ├─► pip install -r requirements.txt
    │       │
    │       └─► CodeArtifact pip proxy  ──► PyPI (cache miss)
    │                                   ──► CodeArtifact cache (cache hit)
    │
    └─► npm install
            │
            └─► CodeArtifact npm proxy  ──► npmjs.com (cache miss)
                                        ──► CodeArtifact cache (cache hit)
```

**Benefits:**
- All dependency traffic goes through CodeArtifact — auditable, centrally controlled
- Cached packages survive PyPI/npmjs outages
- Organization can block or pin specific package versions
- Tokens are short-lived (12h) and scoped to the build

---

## Part 2: Disaster Recovery

### Design Principles

| Principle | Implementation |
|-----------|----------------|
| **RPO ≤ 24 hours** | Daily automated snapshots via AWS Backup |
| **RTO ≤ 30 minutes** | Pre-staged backup vault in us-west-2; documented recovery runbook |
| **Cross-Region Isolation** | Backups copied to us-west-2 automatically after every snapshot |
| **Encryption** | KMS encryption on both primary vault (us-east-1) and DR vault (us-west-2) |
| **Auditability** | AWS Backup creates audit trails; all backup events logged to CloudWatch |

### Backup Architecture

```
us-east-1 (PRIMARY REGION)
┌────────────────────────────────────┐
│  RDS PostgreSQL (db.t3.micro)      │
│  ┌──────────────────────────────┐  │
│  │ Automated Backups: 7-day     │  │
│  │ Multi-AZ: configurable       │  │
│  │ Encryption: KMS              │  │
│  └──────────────────────────────┘  │
│          │                         │
│          │ AWS Backup Plan          │
│          │ Schedule: cron(0 2 * * ?) │
│          │ (daily at 02:00 UTC)     │
│          ▼                         │
│  ┌──────────────────────────────┐  │
│  │ Backup Vault (us-east-1)     │  │
│  │ Retention: 35 days           │  │
│  └──────────────────────────────┘  │
│          │                         │
└──────────┼─────────────────────────┘
           │ Cross-Region Copy Rule
           │ (triggered after snapshot)
           ▼
us-west-2 (DR REGION)
┌────────────────────────────────────┐
│  ┌──────────────────────────────┐  │
│  │ DR Backup Vault (us-west-2)  │  │
│  │ Retention: 35 days           │  │
│  │ Encryption: KMS (us-west-2)  │  │
│  └──────────────────────────────┘  │
│          │                         │
│          │ On DR Trigger            │
│          ▼                         │
│  Restore RDS from backup point     │
│  (new DB instance in us-west-2)    │
└────────────────────────────────────┘
```

### Recovery Time Breakdown (RTO Analysis)

| Step | Estimated Duration |
|------|--------------------|
| Identify failure & declare DR | 2 min |
| Locate latest backup in us-west-2 vault | 1 min |
| Initiate RDS restore | 1 min |
| RDS provisioning & startup | 15–20 min |
| DNS/endpoint update | 2 min |
| Application health check | 2 min |
| **Total** | **~23–28 min ≤ 30 min RTO** |

---

## Security Model

### IAM Least-Privilege

- GitHub Actions uses OIDC federation — **no long-lived AWS keys stored in GitHub secrets**
- The OIDC role has only the permissions needed: `ecr:*`, `codeartifact:GetAuthorizationToken`, `s3:GetObject` (for Terraform state)
- AWS Backup role has `rds:CreateDBSnapshot`, `backup:*`, and cross-region replication permissions only

### Secrets Management

- No secrets committed to the repository
- `terraform.tfvars` is git-ignored; `.example` file documents required variables
- Database passwords managed via AWS Secrets Manager (referenced in Terraform output)

---

## Trade-offs & Alternatives Considered

| Decision | Alternative | Why This Choice |
|----------|-------------|-----------------|
| GitHub Actions | AWS CodePipeline | Simpler, no extra AWS resources, better developer UX |
| Terraform | CloudFormation | Multi-cloud portability, richer ecosystem, better state management |
| ECR Enhanced Scanning | Trivy/Snyk | Native integration, no extra tooling, Inspector scans at push time |
| AWS Backup | Custom Lambda snapshots | Fully managed, audit-compliant, cross-region copy built-in |
