#!/usr/bin/env bash
##############################################################################
# check-ecr-scan.sh
#
# Query ECR image scan findings and fail (exit 1) if any HIGH or CRITICAL
# vulnerabilities are found. This script is the pipeline CVE gate.
#
# Usage:
#   ./check-ecr-scan.sh --repository <name> --tag <tag> --region <region>
#
# Exit codes:
#   0 — scan clean (no HIGH or CRITICAL CVEs)
#   1 — HIGH or CRITICAL CVEs found, or scan failed
##############################################################################

set -euo pipefail

REPOSITORY=""
IMAGE_TAG=""
REGION="us-east-1"

usage() {
  echo "Usage: $0 --repository <name> --tag <image-tag> [--region <aws-region>]"
  exit 1
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --repository) REPOSITORY="$2"; shift 2 ;;
    --tag)        IMAGE_TAG="$2";  shift 2 ;;
    --region)     REGION="$2";     shift 2 ;;
    *) usage ;;
  esac
done

[[ -z "$REPOSITORY" || -z "$IMAGE_TAG" ]] && usage

echo "============================================================"
echo " FinCorp CVE Gate — ECR Image Scan Check"
echo " Repository : $REPOSITORY"
echo " Image Tag  : $IMAGE_TAG"
echo " Region     : $REGION"
echo "============================================================"

FINDINGS=$(aws ecr describe-image-scan-findings \
  --repository-name "$REPOSITORY" \
  --image-id imageTag="$IMAGE_TAG" \
  --region "$REGION" \
  --output json)

SCAN_STATUS=$(echo "$FINDINGS" | jq -r '.imageScanStatus.status')

if [[ "$SCAN_STATUS" != "COMPLETE" ]]; then
  echo "ERROR: Scan status is '${SCAN_STATUS}', expected COMPLETE."
  echo "       Run this script after the scan has finished."
  exit 1
fi

SEVERITY_COUNTS=$(echo "$FINDINGS" | jq -r '.imageScanFindings.findingSeverityCounts // {}')

CRITICAL=$(echo "$SEVERITY_COUNTS" | jq -r '.CRITICAL // 0')
HIGH=$(echo "$SEVERITY_COUNTS" | jq -r '.HIGH     // 0')
MEDIUM=$(echo "$SEVERITY_COUNTS" | jq -r '.MEDIUM  // 0')
LOW=$(echo "$SEVERITY_COUNTS"    | jq -r '.LOW     // 0')
INFO=$(echo "$SEVERITY_COUNTS"   | jq -r '.INFORMATIONAL // 0')

echo ""
echo " Scan Results Summary:"
echo " ┌─────────────────┬───────┐"
printf " │ %-15s │ %5s │\n" "Severity"     "Count"
echo " ├─────────────────┼───────┤"
printf " │ %-15s │ %5s │\n" "CRITICAL"     "$CRITICAL"
printf " │ %-15s │ %5s │\n" "HIGH"         "$HIGH"
printf " │ %-15s │ %5s │\n" "MEDIUM"       "$MEDIUM"
printf " │ %-15s │ %5s │\n" "LOW"          "$LOW"
printf " │ %-15s │ %5s │\n" "INFORMATIONAL" "$INFO"
echo " └─────────────────┴───────┘"
echo ""

# Print HIGH/CRITICAL CVE details for audit trail
if [[ "$CRITICAL" -gt 0 || "$HIGH" -gt 0 ]]; then
  echo " HIGH / CRITICAL findings detail:"
  echo "$FINDINGS" | jq -r '
    .imageScanFindings.findings[]
    | select(.severity == "CRITICAL" or .severity == "HIGH")
    | "  [\(.severity)] \(.name) — \(.description[:120])..."
  ' 2>/dev/null || true
  echo ""
fi

# ── CVE Gate Decision ────────────────────────────────────────────────────────
if [[ "$CRITICAL" -gt 0 || "$HIGH" -gt 0 ]]; then
  echo "================================================================"
  echo " ✗  PIPELINE GATE: FAILED"
  echo "    Found $CRITICAL CRITICAL and $HIGH HIGH vulnerabilities."
  echo "    The image is NOT safe to deploy."
  echo "    Remediate CVEs and rebuild the image."
  echo "================================================================"
  exit 1
fi

echo "================================================================"
echo " ✓  PIPELINE GATE: PASSED"
echo "    No HIGH or CRITICAL vulnerabilities found."
echo "    Image is cleared for deployment."
echo "================================================================"
exit 0
