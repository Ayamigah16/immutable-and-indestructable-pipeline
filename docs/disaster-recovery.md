# Disaster Recovery Runbook

## Overview

| Property | Value |
|----------|-------|
| **RTO Target** | ≤ 30 minutes |
| **RPO Target** | ≤ 24 hours |
| **Primary Region** | us-east-1 |
| **DR Region** | us-west-2 |
| **Backup Schedule** | Daily at 02:00 UTC |
| **Backup Retention** | 35 days (daily), 84 days (weekly) |
| **Cross-Region Copy** | Automatic, triggered after every snapshot |

---

## Architecture

```
us-east-1 (PRIMARY)
┌─────────────────────────────────────────────────────┐
│  RDS PostgreSQL 15 (fincorp-primary)                │
│  ┌────────────────────────────────────────────────┐ │
│  │  Encrypted (KMS) │ Multi-AZ optional           │ │
│  │  Backup Window: 02:00–03:00 UTC                │ │
│  │  Retention: 7 days (native) + AWS Backup       │ │
│  └────────────────────────────────────────────────┘ │
│          │                                          │
│  AWS Backup Plan: fincorp-daily-backup              │
│  Schedule: cron(0 2 * * ? *)                        │
│          │                                          │
│  Primary Vault: fincorp-primary-vault               │
│  (Retention: 35 days daily, 84 days weekly)         │
└──────────┼──────────────────────────────────────────┘
           │
           │ Cross-Region Copy Rule (automatic)
           │ Copies every recovery point to DR vault
           ▼
us-west-2 (DR)
┌─────────────────────────────────────────────────────┐
│  DR Vault: fincorp-dr-vault                         │
│  (Retention: 35 days)                               │
│  (KMS encrypted with us-west-2 key)                 │
│          │                                          │
│          │ On DR trigger                            │
│          ▼                                          │
│  Restored RDS: fincorp-primary-restored             │
│  (Same engine, same data as recovery point)         │
└─────────────────────────────────────────────────────┘
```

---

## Backup Schedule

| Rule | Schedule | Retention | Cross-Region Copy |
|------|----------|-----------|-------------------|
| Daily | `cron(0 2 * * ? *)` — 02:00 UTC | 35 days | Yes (us-west-2) |
| Weekly | `cron(0 3 ? * SUN *)` — Sunday 03:00 UTC | 84 days | No |

---

## DR Runbook — Step-by-Step

### When to invoke DR

Invoke this runbook when:
- AWS declares an us-east-1 service disruption affecting RDS
- The primary RDS instance is unrecoverable or unavailable for > 15 minutes
- During scheduled quarterly DR drills

---

### Phase 1: Declare the DR Event

**Time: T+0 → T+2 min**

1. Confirm the failure — check AWS Health Dashboard for us-east-1 RDS status
2. Page the on-call DBA and platform lead
3. Open an incident bridge / war room
4. Record the start time — this is your RTO clock start

---

### Phase 2: Locate the Latest Recovery Point

**Time: T+2 → T+3 min**

```bash
# List recovery points in the DR vault (us-west-2)
aws backup list-recovery-points-by-backup-vault \
  --backup-vault-name fincorp-dr-vault \
  --region us-west-2 \
  --by-resource-type RDS \
  --query "RecoveryPoints | sort_by(@, &CreationDate) | [-1:] | [*].{ARN:RecoveryPointArn, Created:CreationDate, Status:Status}" \
  --output table
```

Note the ARN of the latest `COMPLETED` recovery point — this is your restore target.

**RPO check**: Compute the data loss window:
```
Data Loss = Current Time - Recovery Point Creation Time
```
If this exceeds 24 hours, escalate — the backup may not have copied to DR yet.

---

### Phase 3: Initiate Restore

**Time: T+3 → T+4 min**

**Option A — Script (recommended):**
```bash
./scripts/dr-recovery.sh \
  --dr-region us-west-2 \
  --vault-name fincorp-dr-vault \
  --target-db fincorp-primary-restored \
  --subnet-group <dr-subnet-group-name> \
  --security-group <dr-security-group-id> \
  --db-class db.t3.micro
```

**Option B — AWS Console:**
1. Navigate to **AWS Backup** → Vaults → `fincorp-dr-vault` (us-west-2)
2. Select the latest recovery point → **Restore**
3. Configure:
   - DB Instance Identifier: `fincorp-primary-restored`
   - DB Instance Class: match production (`db.t3.micro` or equivalent)
   - DB Subnet Group: select the us-west-2 subnet group
   - VPC Security Groups: select the DR security group
   - Public Access: No
4. Click **Restore backup**

**Option C — GitHub Actions:**

Navigate to:  
`Actions → 02 · Disaster Recovery — Simulate & Recover → Run workflow`

Fill in the inputs and type `CONFIRM`.

---

### Phase 4: Wait for Restore

**Time: T+4 → T+24 min (estimated)**

The restore job typically takes **15–20 minutes**. Monitor progress:

```bash
# Check restore job status
aws backup list-restore-jobs \
  --region us-west-2 \
  --query "RestoreJobs | sort_by(@, &CreationDate) | [-1:] | [*].{ID:RestoreJobId, Status:Status, Percent:PercentDone}" \
  --output table

# Check RDS instance status
aws rds describe-db-instances \
  --db-instance-identifier fincorp-primary-restored \
  --region us-west-2 \
  --query "DBInstances[0].{Status:DBInstanceStatus, Endpoint:Endpoint.Address}" \
  --output table
```

---

### Phase 5: Verify and Cutover

**Time: T+24 → T+28 min**

```bash
# 1. Get the new endpoint
NEW_ENDPOINT=$(aws rds describe-db-instances \
  --db-instance-identifier fincorp-primary-restored \
  --region us-west-2 \
  --query "DBInstances[0].Endpoint.Address" \
  --output text)

echo "New endpoint: $NEW_ENDPOINT"

# 2. Test connectivity (requires psql and DB credentials)
psql "host=$NEW_ENDPOINT port=5432 dbname=fincorp user=fincorp_admin sslmode=require" \
  -c "SELECT NOW(), current_database();"

# 3. Verify row counts on critical tables
psql "host=$NEW_ENDPOINT ..." -c "\dt"
```

**Cutover:**
1. Update application configuration to point to the new endpoint
2. If using Route 53 CNAME: update the DNS record to the new endpoint
3. Restart application pods/tasks to pick up the new connection string
4. Monitor application health checks and logs for 5 minutes

---

### Phase 6: Declare Recovery Complete

**Time: T+28 → T+30 min**

1. Announce recovery on the incident bridge
2. Calculate actual RTO: `Recovery Complete Time - Incident Start Time`
3. Verify RTO ≤ 30 minutes (FinCorp SLA)
4. Update the incident ticket with timeline and RTO measurement
5. Schedule a post-mortem for the following business day

---

## DR Drill Procedure

Run quarterly drills to validate RTO < 30 minutes and test the runbook.

### Drill Checklist

- [ ] Notify stakeholders of drill window (24h in advance)
- [ ] Verify us-west-2 DR vault has recent recovery points
- [ ] Confirm DR subnet group and security group exist in us-west-2
- [ ] Set `deletion_protection = false` on the test RDS instance
- [ ] Execute `simulate-region-failure.sh --confirm`
- [ ] Start recovery timer
- [ ] Execute `dr-recovery.sh`
- [ ] Verify restored DB is reachable
- [ ] Record actual RTO
- [ ] Clean up: delete `fincorp-primary-restored` after drill
- [ ] Redeploy `fincorp-primary` via Terraform
- [ ] Document drill results in the DR log

### Automated Drill (GitHub Actions)

```
Actions → 02 · Disaster Recovery — Simulate & Recover → Run workflow
```

The workflow automates all phases and posts a summary including RTO.

---

## Backup Monitoring

### Verify backups are running

```bash
# List last 7 backup jobs in us-east-1
aws backup list-backup-jobs \
  --region us-east-1 \
  --by-backup-vault-name fincorp-primary-vault \
  --by-resource-type RDS \
  --query "BackupJobs | sort_by(@, &CreationDate) | [-7:] | [*].{ID:BackupJobId, Status:State, Created:CreationDate}" \
  --output table

# Verify cross-region copies in us-west-2
aws backup list-copy-jobs \
  --region us-west-2 \
  --by-destination-vault-arn <dr-vault-arn> \
  --query "CopyJobs | sort_by(@, &CreationDate) | [-7:] | [*].{Status:State, Created:CreationDate}" \
  --output table
```

### CloudWatch Alarm

`fincorp-backup-job-failed` — triggers if any backup job fails. Verify this alarm is in an `OK` state daily.

---

## Key Contacts

| Role | Responsibility |
|------|---------------|
| Platform Lead | DR decision authority |
| On-call DBA | Database restore execution |
| App Lead | Application cutover and validation |
| Security | Incident documentation |

---

## Recovery Point Reference

| Scenario | Recovery Point to Use |
|----------|----------------------|
| Daily data loss acceptable | Latest daily backup |
| Specific point-in-time required | Check native RDS PITR window (7 days) |
| Weekly consistency check | Latest weekly backup |
