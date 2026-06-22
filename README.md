# The "Immutable & Indestructible" Pipeline

> **FinCorp** — Secure, Auditable Software Supply Chain with Cross-Region Disaster Recovery

[![Pipeline Status](https://github.com/Ayamigah16/immutable-and-indestructable-pipeline/actions/workflows/01-artifact-pipeline.yml/badge.svg)](https://github.com/Ayamigah16/immutable-and-indestructable-pipeline/actions)
[![DR Test](https://github.com/Ayamigah16/immutable-and-indestructable-pipeline/actions/workflows/02-dr-test.yml/badge.svg)](https://github.com/Ayamigah16/immutable-and-indestructable-pipeline/actions)

---

## Overview

This project implements a **highly secure, auditable CI/CD pipeline** that produces immutable artifacts, paired with a **Cross-Region Disaster Recovery** strategy that guarantees RTO ≤ 30 minutes for FinCorp's critical database.

### Objectives

| # | Objective | Status |
|---|-----------|--------|
| 1 | Immutable artifact pipeline via Amazon ECR (tag immutability + image scanning) | ✅ |
| 2 | AWS CodeArtifact as upstream proxy for `npm` and `pip` | ✅ |
| 3 | Build gate: fail pipeline on HIGH/CRITICAL CVEs | ✅ |
| 4 | RDS PostgreSQL in `us-east-1` with automated backups | ✅ |
| 5 | AWS Backup cross-region copy to `us-west-2` (daily) | ✅ |
| 6 | DR simulation: delete primary DB, restore from backup in `us-west-2` | ✅ |

---

## Architecture

```
┌─────────────────────────────────────────────────────────────────────┐
│                     ARTIFACT PIPELINE                               │
│                                                                     │
│  GitHub Push ──► GitHub Actions ──► CodeArtifact (npm/pip proxy)   │
│                       │                                             │
│                  Build & Test                                       │
│                       │                                             │
│                  Docker Build ──► ECR Push ──► ECR Scan             │
│                                        │                            │
│                              Tag Immutability ON                    │
│                              Image Scanning ON                      │
│                                        │                            │
│                              HIGH/CRITICAL? ──► FAIL BUILD          │
│                              CLEAN?          ──► PASS               │
└─────────────────────────────────────────────────────────────────────┘

┌─────────────────────────────────────────────────────────────────────┐
│                    DISASTER RECOVERY                                 │
│                                                                     │
│  us-east-1 (PRIMARY)              us-west-2 (SECONDARY)            │
│  ┌─────────────────┐              ┌─────────────────┐              │
│  │  RDS PostgreSQL  │──Daily──────►│  Backup Vault   │              │
│  │  (Primary)       │  Snapshot    │  (Cross-Region) │              │
│  └─────────────────┘  + Copy      └─────────────────┘              │
│                                           │                          │
│  Simulate Failure: Delete Primary DB      │                          │
│                                           ▼                          │
│                                   Restore RDS in us-west-2          │
│                                   (Target RTO: ≤ 30 min)            │
└─────────────────────────────────────────────────────────────────────┘
```

---

## Repository Structure

```
immutable-and-indestructable-pipeline/
├── .github/
│   └── workflows/
│       ├── 01-artifact-pipeline.yml   # Build → Scan → Push → Gate
│       └── 02-dr-test.yml             # DR simulation & recovery
├── app/                               # FinCorp sample application
│   ├── src/
│   │   └── main.py                   # FastAPI application
│   ├── Dockerfile                    # Multi-stage, hardened
│   ├── requirements.txt              # Python deps (via CodeArtifact pip)
│   └── .dockerignore
├── infrastructure/
│   └── terraform/
│       ├── modules/
│       │   ├── ecr/                  # ECR — immutability + scanning
│       │   ├── codeartifact/         # CodeArtifact — npm/pip proxies
│       │   ├── rds/                  # RDS PostgreSQL us-east-1
│       │   └── backup/               # AWS Backup cross-region
│       └── environments/
│           └── prod/                 # Production environment wiring
├── scripts/
│   ├── configure-codeartifact.sh    # Auth tokens for npm/pip
│   ├── check-ecr-scan.sh            # CVE gate (fail on HIGH/CRITICAL)
│   ├── simulate-region-failure.sh   # DR drill: delete primary RDS
│   └── dr-recovery.sh               # Restore RDS in us-west-2
├── docs/
│   ├── architecture.md              # Detailed architecture decisions
│   ├── artifact-pipeline.md         # Pipeline runbook
│   └── disaster-recovery.md         # DR runbook (RTO/RPO, steps)
└── README.md
```

---

## Quick Start

### Prerequisites

- AWS CLI v2 configured with appropriate IAM permissions
- Terraform >= 1.6
- Docker >= 24
- GitHub repository secrets configured (see [Pipeline Docs](docs/artifact-pipeline.md))

### 1. Deploy Infrastructure

```bash
cd infrastructure/terraform/environments/prod
cp terraform.tfvars.example terraform.tfvars
# Edit terraform.tfvars with your values
terraform init
terraform plan
terraform apply
```

### 2. Configure Package Proxies

```bash
# Authenticate to CodeArtifact and configure npm + pip
./scripts/configure-codeartifact.sh
```

### 3. Run the Pipeline

Push to `main` or any `feature/**` branch — GitHub Actions triggers automatically.

### 4. DR Simulation

```bash
# Step 1: Simulate region failure (deletes primary RDS)
./scripts/simulate-region-failure.sh

# Step 2: Restore from backup in us-west-2
./scripts/dr-recovery.sh
```

---

## Branches

| Branch | Purpose |
|--------|---------|
| `main` | Production-ready, protected |
| `feature/artifact-pipeline` | ECR + CodeArtifact + CI/CD pipeline |
| `feature/disaster-recovery` | RDS + AWS Backup + DR scripts |

---

## Security Highlights

- **Tag Immutability**: ECR images cannot be overwritten once pushed — guaranteed artifact traceability
- **Image Scanning**: Every push triggers AWS ECR enhanced scanning (Amazon Inspector)
- **CVE Gate**: Pipeline fails automatically if `HIGH` or `CRITICAL` vulnerabilities are detected
- **CodeArtifact Proxy**: All npm/pip dependencies are proxied through CodeArtifact — no direct internet access from build agents
- **Encryption at Rest**: RDS and Backup vaults use AWS KMS encryption
- **Cross-Region Replication**: Backups replicated to `us-west-2` daily, ensuring resilience against full-region outages

---

## Documentation

- [Architecture & Design Decisions](docs/architecture.md)
- [Artifact Pipeline Runbook](docs/artifact-pipeline.md)
- [Disaster Recovery Runbook](docs/disaster-recovery.md)

---

## Author

**Abraham Ayamigah** — Senior Platform/DevSecOps Engineer  
FinCorp — DOM12: Artifact Management Module Evaluation
