#!/usr/bin/env bash
##############################################################################
# configure-codeartifact.sh
#
# Obtains a short-lived CodeArtifact auth token and configures both npm and
# pip to use FinCorp's CodeArtifact repositories as their package source.
#
# Run this script before installing dependencies locally or in CI (when not
# using the GitHub Actions workflow which handles this automatically).
#
# Prerequisites:
#   - AWS CLI v2 configured with valid credentials
#   - Environment variables (or edit defaults below):
#       CODEARTIFACT_DOMAIN        — CodeArtifact domain name
#       CODEARTIFACT_DOMAIN_OWNER  — AWS account ID owning the domain
#       CODEARTIFACT_NPM_REPO      — npm repository name
#       CODEARTIFACT_PIP_REPO      — pip repository name
#       AWS_REGION                 — AWS region (default: us-east-1)
##############################################################################

set -euo pipefail

DOMAIN="${CODEARTIFACT_DOMAIN:-fincorp}"
OWNER="${CODEARTIFACT_DOMAIN_OWNER:-}"
NPM_REPO="${CODEARTIFACT_NPM_REPO:-fincorp-npm}"
PIP_REPO="${CODEARTIFACT_PIP_REPO:-fincorp-pip}"
REGION="${AWS_REGION:-us-east-1}"

if [[ -z "$OWNER" ]]; then
  OWNER=$(aws sts get-caller-identity --query Account --output text)
fi

echo "============================================================"
echo " Configuring CodeArtifact proxy"
echo " Domain  : $DOMAIN (owner: $OWNER)"
echo " npm repo: $NPM_REPO"
echo " pip repo: $PIP_REPO"
echo " Region  : $REGION"
echo "============================================================"

# Obtain a 12-hour authorization token
TOKEN=$(aws codeartifact get-authorization-token \
  --domain "$DOMAIN" \
  --domain-owner "$OWNER" \
  --region "$REGION" \
  --duration-seconds 43200 \
  --query authorizationToken \
  --output text)

echo "Token obtained (expires in 12 hours)."

# ── npm ─────────────────────────────────────────────────────────────────────

NPM_ENDPOINT=$(aws codeartifact get-repository-endpoint \
  --domain "$DOMAIN" \
  --domain-owner "$OWNER" \
  --repository "$NPM_REPO" \
  --format npm \
  --region "$REGION" \
  --query repositoryEndpoint \
  --output text)

# Strip protocol for .npmrc auth line
NPM_REGISTRY_STRIPPED="${NPM_ENDPOINT#https:}"

npm config set registry "$NPM_ENDPOINT"
npm config set "//${NPM_REGISTRY_STRIPPED}:_authToken" "$TOKEN"

echo "npm configured → $NPM_ENDPOINT"

# ── pip ─────────────────────────────────────────────────────────────────────

PIP_ENDPOINT=$(aws codeartifact get-repository-endpoint \
  --domain "$DOMAIN" \
  --domain-owner "$OWNER" \
  --repository "$PIP_REPO" \
  --format pypi \
  --region "$REGION" \
  --query repositoryEndpoint \
  --output text)

PIP_INDEX_URL="https://aws:${TOKEN}@${PIP_ENDPOINT#https://}simple/"

pip config set global.index-url "$PIP_INDEX_URL"

echo "pip configured → $PIP_ENDPOINT"

echo ""
echo "Done. npm and pip will now pull packages through CodeArtifact."
echo "Token is valid for 12 hours."
