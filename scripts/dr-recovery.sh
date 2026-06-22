#!/usr/bin/env bash
##############################################################################
# dr-recovery.sh
#
# Disaster Recovery — Restores the FinCorp RDS database in us-west-2 from
# the latest recovery point in the DR backup vault.
#
# Target RTO: ≤ 30 minutes from invocation to database available.
#
# Usage:
#   ./dr-recovery.sh \
#     --dr-region us-west-2 \
#     --vault-name fincorp-dr-vault \
#     --target-db fincorp-primary-restored \
#     --subnet-group <dr-subnet-group-name> \
#     --security-group <dr-sg-id> \
#     [--recovery-point <arn>]   # defaults to latest
#
# Prerequisites:
#   - AWS CLI v2, jq
#   - AWS credentials with backup:StartRestoreJob, rds:* permissions
#   - DR subnet group and security group must exist in us-west-2
##############################################################################

set -euo pipefail

DR_REGION="us-west-2"
VAULT_NAME="fincorp-dr-vault"
TARGET_DB=""
SUBNET_GROUP=""
SECURITY_GROUP=""
RECOVERY_POINT_ARN=""
DB_CLASS="db.t3.micro"

usage() {
  echo ""
  echo "Usage: $0 --target-db <id> --subnet-group <name> --security-group <sg-id>"
  echo "          [--dr-region <region>] [--vault-name <name>]"
  echo "          [--recovery-point <arn>] [--db-class <class>]"
  echo ""
  exit 1
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --dr-region)        DR_REGION="$2";        shift 2 ;;
    --vault-name)       VAULT_NAME="$2";        shift 2 ;;
    --target-db)        TARGET_DB="$2";         shift 2 ;;
    --subnet-group)     SUBNET_GROUP="$2";      shift 2 ;;
    --security-group)   SECURITY_GROUP="$2";    shift 2 ;;
    --recovery-point)   RECOVERY_POINT_ARN="$2"; shift 2 ;;
    --db-class)         DB_CLASS="$2";          shift 2 ;;
    *) usage ;;
  esac
done

[[ -z "$TARGET_DB" || -z "$SUBNET_GROUP" || -z "$SECURITY_GROUP" ]] && usage

START_TIME=$(date -u +%Y-%m-%dT%H:%M:%SZ)
START_EPOCH=$(date +%s)
RECOVERY_LOG="dr-recovery-$(date +%Y%m%d-%H%M%S).log"

echo "================================================================"
echo " FinCorp DR Recovery — Restoring Database in $DR_REGION"
echo " Target DB     : $TARGET_DB"
echo " Vault         : $VAULT_NAME"
echo " DR Region     : $DR_REGION"
echo " Start Time    : $START_TIME"
echo "================================================================"
echo ""

{
  echo "=== DR RECOVERY START ==="
  echo "Start Time    : $START_TIME"
  echo "Operator      : $(aws sts get-caller-identity --query Arn --output text)"
  echo "Target DB     : $TARGET_DB"
  echo "DR Region     : $DR_REGION"
  echo "Vault         : $VAULT_NAME"
} | tee "$RECOVERY_LOG"

# ── Step 1: Find the latest recovery point ───────────────────────────────────

echo ""
echo "Step 1: Finding latest recovery point in $VAULT_NAME ($DR_REGION)..."

if [[ -z "$RECOVERY_POINT_ARN" ]]; then
  RECOVERY_POINT_ARN=$(aws backup list-recovery-points-by-backup-vault \
    --backup-vault-name "$VAULT_NAME" \
    --region "$DR_REGION" \
    --by-resource-type "RDS" \
    --query "RecoveryPoints | sort_by(@, &CreationDate) | [-1].RecoveryPointArn" \
    --output text)

  if [[ -z "$RECOVERY_POINT_ARN" || "$RECOVERY_POINT_ARN" == "None" ]]; then
    echo "ERROR: No RDS recovery points found in vault '$VAULT_NAME' in $DR_REGION."
    echo "       Verify cross-region backup copies have completed."
    exit 1
  fi
fi

CREATION_DATE=$(aws backup describe-recovery-point \
  --backup-vault-name "$VAULT_NAME" \
  --recovery-point-arn "$RECOVERY_POINT_ARN" \
  --region "$DR_REGION" \
  --query "CreationDate" \
  --output text)

echo "  Recovery Point ARN  : $RECOVERY_POINT_ARN"
echo "  Recovery Point Date : $CREATION_DATE"
echo ""

echo "  Recovery point: $RECOVERY_POINT_ARN (created: $CREATION_DATE)" >> "$RECOVERY_LOG"

# ── Step 2: Get IAM role for restore ─────────────────────────────────────────

echo "Step 2: Resolving restore IAM role..."
ACCOUNT_ID=$(aws sts get-caller-identity --query Account --output text)
RESTORE_ROLE_ARN="arn:aws:iam::${ACCOUNT_ID}:role/fincorp-aws-backup-role"
echo "  Role: $RESTORE_ROLE_ARN"
echo ""

# ── Step 3: Initiate restore job ─────────────────────────────────────────────

echo "Step 3: Initiating restore job..."

RESTORE_JOB_ID=$(aws backup start-restore-job \
  --recovery-point-arn "$RECOVERY_POINT_ARN" \
  --iam-role-arn "$RESTORE_ROLE_ARN" \
  --region "$DR_REGION" \
  --metadata \
    "DBInstanceIdentifier=$TARGET_DB" \
    "DBSubnetGroupName=$SUBNET_GROUP" \
    "VpcSecurityGroupIds=$SECURITY_GROUP" \
    "DBInstanceClass=$DB_CLASS" \
    "MultiAZ=false" \
    "PubliclyAccessible=false" \
    "AutoMinorVersionUpgrade=true" \
  --query "RestoreJobId" \
  --output text)

echo "  Restore Job ID: $RESTORE_JOB_ID"
echo "  Restore Job ID: $RESTORE_JOB_ID" >> "$RECOVERY_LOG"
echo ""

# ── Step 4: Poll restore job status ──────────────────────────────────────────

echo "Step 4: Waiting for restore to complete (this typically takes 15–20 minutes)..."
echo ""

RESTORE_STATUS="RUNNING"
POLL_COUNT=0
MAX_POLLS=80  # 80 × 30s = 40 minutes timeout

while [[ "$RESTORE_STATUS" == "RUNNING" || "$RESTORE_STATUS" == "PENDING" ]]; do
  POLL_COUNT=$((POLL_COUNT + 1))

  if [[ $POLL_COUNT -gt $MAX_POLLS ]]; then
    echo "ERROR: Restore job timed out after 40 minutes."
    echo "       Check AWS Backup console for job $RESTORE_JOB_ID"
    exit 1
  fi

  ELAPSED=$(( $(date +%s) - START_EPOCH ))
  ELAPSED_MIN=$(( ELAPSED / 60 ))
  ELAPSED_SEC=$(( ELAPSED % 60 ))

  RESTORE_STATUS=$(aws backup describe-restore-job \
    --restore-job-id "$RESTORE_JOB_ID" \
    --region "$DR_REGION" \
    --query "Status" \
    --output text)

  printf "  [%02d:%02d] Restore status: %-12s (poll %d/%d)\r" \
    "$ELAPSED_MIN" "$ELAPSED_SEC" "$RESTORE_STATUS" "$POLL_COUNT" "$MAX_POLLS"

  [[ "$RESTORE_STATUS" == "COMPLETED" ]] && break
  [[ "$RESTORE_STATUS" == "FAILED" || "$RESTORE_STATUS" == "ABORTED" ]] && {
    echo ""
    echo "ERROR: Restore job $RESTORE_JOB_ID ended with status: $RESTORE_STATUS"
    aws backup describe-restore-job \
      --restore-job-id "$RESTORE_JOB_ID" \
      --region "$DR_REGION" \
      --query "StatusMessage" \
      --output text
    exit 1
  }

  sleep 30
done

echo ""

# ── Step 5: Verify the restored instance ─────────────────────────────────────

echo ""
echo "Step 5: Verifying restored RDS instance..."

# Wait for RDS to become available
aws rds wait db-instance-available \
  --db-instance-identifier "$TARGET_DB" \
  --region "$DR_REGION"

RESTORED_ENDPOINT=$(aws rds describe-db-instances \
  --db-instance-identifier "$TARGET_DB" \
  --region "$DR_REGION" \
  --query "DBInstances[0].Endpoint.Address" \
  --output text)

RESTORED_STATUS=$(aws rds describe-db-instances \
  --db-instance-identifier "$TARGET_DB" \
  --region "$DR_REGION" \
  --query "DBInstances[0].DBInstanceStatus" \
  --output text)

END_TIME=$(date -u +%Y-%m-%dT%H:%M:%SZ)
END_EPOCH=$(date +%s)
TOTAL_SECONDS=$(( END_EPOCH - START_EPOCH ))
TOTAL_MINUTES=$(( TOTAL_SECONDS / 60 ))
TOTAL_REMAINING=$(( TOTAL_SECONDS % 60 ))

echo "  Status   : $RESTORED_STATUS"
echo "  Endpoint : $RESTORED_ENDPOINT"
echo "  Region   : $DR_REGION"
echo ""

# ── Final Report ──────────────────────────────────────────────────────────────

{
  echo ""
  echo "=== DR RECOVERY COMPLETE ==="
  echo "End Time        : $END_TIME"
  echo "Total Duration  : ${TOTAL_MINUTES}m ${TOTAL_REMAINING}s"
  echo "RTO Target      : 30 minutes"
  echo "RTO Met         : $([ $TOTAL_MINUTES -le 30 ] && echo YES || echo NO)"
  echo "Restored DB     : $TARGET_DB"
  echo "DR Endpoint     : $RESTORED_ENDPOINT"
  echo "DB Status       : $RESTORED_STATUS"
} | tee -a "$RECOVERY_LOG"

echo "================================================================"
echo " DR Recovery Complete"
echo ""
echo " Duration  : ${TOTAL_MINUTES}m ${TOTAL_REMAINING}s"
echo " RTO ≤ 30m : $([ $TOTAL_MINUTES -le 30 ] && echo '✓ YES — SLA MET' || echo '✗ NO — SLA BREACHED')"
echo " New DB    : $TARGET_DB ($RESTORED_STATUS)"
echo " Endpoint  : $RESTORED_ENDPOINT"
echo ""
echo " Log saved : $RECOVERY_LOG"
echo ""
echo " NEXT STEPS:"
echo "   1. Update application connection strings to: $RESTORED_ENDPOINT"
echo "   2. Verify data integrity"
echo "   3. Update DNS CNAME if using Route 53 health checks"
echo "   4. Notify stakeholders of recovery completion"
echo "================================================================"

# Exit with error code if RTO was breached
if [[ $TOTAL_MINUTES -gt 30 ]]; then
  echo "WARNING: RTO of 30 minutes was breached (${TOTAL_MINUTES}m ${TOTAL_REMAINING}s)."
  exit 2
fi

exit 0
