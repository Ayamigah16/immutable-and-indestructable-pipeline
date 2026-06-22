#!/usr/bin/env bash
##############################################################################
# simulate-region-failure.sh
#
# DR Drill — Simulates a us-east-1 region failure by deleting the primary
# RDS instance. Run this ONLY in a controlled DR exercise.
#
# SAFETY CHECKS:
#   1. Requires explicit --confirm flag to prevent accidental execution
#   2. Prints a 10-second countdown before taking action
#   3. Creates a final snapshot before deletion (unless --no-snapshot)
#   4. Records the deletion event in a local drill log
#
# Usage:
#   ./simulate-region-failure.sh \
#     --db-instance <identifier> \
#     --region us-east-1 \
#     --confirm
#
# After running this script, execute dr-recovery.sh to restore in us-west-2.
##############################################################################

set -euo pipefail

DB_INSTANCE=""
REGION="us-east-1"
CONFIRM=false
SKIP_FINAL_SNAPSHOT=false
DRILL_LOG="dr-drill-$(date +%Y%m%d-%H%M%S).log"

usage() {
  echo ""
  echo "Usage: $0 --db-instance <id> [--region <region>] --confirm [--no-snapshot]"
  echo ""
  echo "  --db-instance   RDS instance identifier to delete"
  echo "  --region        AWS region (default: us-east-1)"
  echo "  --confirm       Required safety flag to proceed"
  echo "  --no-snapshot   Skip final snapshot before delete (faster, but lossy)"
  echo ""
  echo "Example:"
  echo "  $0 --db-instance fincorp-primary --region us-east-1 --confirm"
  echo ""
  exit 1
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --db-instance)    DB_INSTANCE="$2";       shift 2 ;;
    --region)         REGION="$2";             shift 2 ;;
    --confirm)        CONFIRM=true;            shift ;;
    --no-snapshot)    SKIP_FINAL_SNAPSHOT=true; shift ;;
    *) usage ;;
  esac
done

[[ -z "$DB_INSTANCE" ]] && usage
[[ "$CONFIRM" != true ]] && {
  echo "ERROR: --confirm flag is required. This script deletes a production database."
  echo "       Run with --confirm only during an authorised DR drill."
  usage
}

TIMESTAMP=$(date -u +%Y-%m-%dT%H:%M:%SZ)
SNAPSHOT_ID="${DB_INSTANCE}-dr-drill-$(date +%Y%m%d%H%M)"

echo "================================================================"
echo " FinCorp DR Drill — Simulating Region Failure"
echo " Database  : $DB_INSTANCE"
echo " Region    : $REGION"
echo " Timestamp : $TIMESTAMP"
echo "================================================================"
echo ""

# Verify the DB instance exists and capture its ARN before deletion
echo "Step 1: Verifying RDS instance..."
DB_STATUS=$(aws rds describe-db-instances \
  --db-instance-identifier "$DB_INSTANCE" \
  --region "$REGION" \
  --query "DBInstances[0].DBInstanceStatus" \
  --output text 2>/dev/null) || {
    echo "ERROR: RDS instance '$DB_INSTANCE' not found in region $REGION."
    exit 1
  }

DB_ARN=$(aws rds describe-db-instances \
  --db-instance-identifier "$DB_INSTANCE" \
  --region "$REGION" \
  --query "DBInstances[0].DBInstanceArn" \
  --output text)

echo "  Status : $DB_STATUS"
echo "  ARN    : $DB_ARN"
echo ""

if [[ "$DB_STATUS" != "available" ]]; then
  echo "WARNING: Instance status is '$DB_STATUS', not 'available'."
  echo "         Proceeding anyway — check for unexpected state."
fi

# Countdown to allow last-minute abort (Ctrl+C)
echo "!! DANGER: This will DELETE the production database in $REGION !!"
echo "!! Press Ctrl+C in the next 10 seconds to abort.               !!"
echo ""
for i in $(seq 10 -1 1); do
  printf "  Deleting in %2d seconds...\r" "$i"
  sleep 1
done
echo ""
echo ""

# Log the drill start
{
  echo "=== DR DRILL START ==="
  echo "Timestamp  : $TIMESTAMP"
  echo "Operator   : $(aws sts get-caller-identity --query Arn --output text)"
  echo "DB Instance: $DB_INSTANCE"
  echo "Region     : $REGION"
  echo "DB ARN     : $DB_ARN"
} | tee "$DRILL_LOG"

# Step 2: Disable deletion protection (required before delete)
echo "Step 2: Disabling deletion protection..."
aws rds modify-db-instance \
  --db-instance-identifier "$DB_INSTANCE" \
  --region "$REGION" \
  --no-deletion-protection \
  --apply-immediately
echo "  Deletion protection disabled."
echo ""

# Wait briefly for the modification to apply
sleep 10

# Step 3: Delete the RDS instance
echo "Step 3: Deleting RDS instance..."
if [[ "$SKIP_FINAL_SNAPSHOT" == true ]]; then
  aws rds delete-db-instance \
    --db-instance-identifier "$DB_INSTANCE" \
    --region "$REGION" \
    --skip-final-snapshot
  echo "  Deletion initiated (no final snapshot)."
else
  aws rds delete-db-instance \
    --db-instance-identifier "$DB_INSTANCE" \
    --region "$REGION" \
    --final-db-snapshot-identifier "$SNAPSHOT_ID"
  echo "  Deletion initiated. Final snapshot: $SNAPSHOT_ID"
fi

echo ""

# Step 4: Wait for deletion to complete
echo "Step 4: Waiting for deletion to complete..."
aws rds wait db-instance-deleted \
  --db-instance-identifier "$DB_INSTANCE" \
  --region "$REGION"

echo "  Deletion complete."
echo ""

# Append to drill log
{
  echo ""
  echo "=== DELETION COMPLETE ==="
  echo "Timestamp : $(date -u +%Y-%m-%dT%H:%M:%SZ)"
  echo "Action    : RDS instance $DB_INSTANCE deleted in $REGION"
  echo ""
  echo "NEXT STEP: Run ./scripts/dr-recovery.sh to restore in us-west-2"
} | tee -a "$DRILL_LOG"

echo "================================================================"
echo " Phase 1 Complete: Primary database deleted (region failure simulated)"
echo ""
echo " Drill log saved: $DRILL_LOG"
echo ""
echo " NEXT STEP:"
echo "   ./scripts/dr-recovery.sh \\"
echo "     --dr-region us-west-2 \\"
echo "     --vault-name fincorp-dr-vault \\"
echo "     --target-db ${DB_INSTANCE}-restored \\"
echo "     --subnet-group <dr-subnet-group> \\"
echo "     --security-group <dr-sg-id>"
echo "================================================================"
