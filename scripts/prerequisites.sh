#!/usr/bin/env bash
# =============================================================================
# prerequisites.sh — Validate that all CLI tools and cloud credentials are
# configured correctly before running the agent runtime pipeline.
#
# Usage: ./scripts/prerequisites.sh [--skip-cloud-auth]
# =============================================================================
set -euo pipefail

SKIP_CLOUD_AUTH=false
[[ "${1:-}" == "--skip-cloud-auth" ]] && SKIP_CLOUD_AUTH=true

PASS=0; FAIL=0

ok()   { echo "  ✓ $1"; ((PASS++)) || true; }
fail() { echo "  ✗ $1"; ((FAIL++)) || true; }
hdr()  { echo ""; echo "── $1 ──────────────────────────────────────────"; }

check_cmd() {
  local cmd="$1" label="${2:-$1}"
  if command -v "$cmd" &>/dev/null; then
    ok "${label} $(command -v "$cmd")"
  else
    fail "${label} not found — install it: ${3:-}"
  fi
}

# ── Required CLI tools ───────────────────────────────────────────────────────
hdr "CLI tools"
check_cmd aws       "aws CLI"      "https://aws.amazon.com/cli/"
check_cmd gcloud    "gcloud CLI"   "https://cloud.google.com/sdk"
check_cmd fly       "Fly CLI"      "curl -L https://fly.io/install.sh | sh"
check_cmd terraform "Terraform"    "https://developer.hashicorp.com/terraform/install"
check_cmd docker    "Docker CLI"   "https://docs.docker.com/get-docker/"
check_cmd jq        "jq"           "apt install jq / brew install jq"
check_cmd daytona   "Daytona CLI"  "npm i -g @daytonaio/cli  (optional)" || true

# ── Tool versions ─────────────────────────────────────────────────────────────
hdr "Versions"
command -v aws       &>/dev/null && ok "$(aws --version 2>&1 | head -1)"
command -v gcloud    &>/dev/null && ok "$(gcloud version 2>/dev/null | head -1)"
command -v fly       &>/dev/null && ok "fly $(fly version 2>/dev/null | awk '{print $2}' | head -1)"
command -v terraform &>/dev/null && ok "$(terraform version -json 2>/dev/null | jq -r '.terraform_version // "unknown"' | xargs -I{} echo "terraform {}")"
command -v docker    &>/dev/null && ok "$(docker version --format '{{.Client.Version}}' 2>/dev/null | xargs -I{} echo "docker {}")"

if $SKIP_CLOUD_AUTH; then
  echo ""
  echo "ℹ  --skip-cloud-auth set — skipping credential checks."
else
  # ── AWS credentials ──────────────────────────────────────────────────────────
  hdr "AWS credentials"
  if aws sts get-caller-identity &>/dev/null; then
    ACCT=$(aws sts get-caller-identity --query Account --output text)
    ARN=$(aws sts get-caller-identity  --query Arn     --output text)
    ok "AWS account ${ACCT}"
    ok "Identity    ${ARN}"
  else
    fail "aws sts get-caller-identity failed — run: aws configure or set AWS_PROFILE"
  fi

  # ── GCP credentials ──────────────────────────────────────────────────────────
  hdr "GCP credentials"
  if gcloud auth print-access-token &>/dev/null; then
    GACCT=$(gcloud config get-value account 2>/dev/null)
    GPROJ=$(gcloud config get-value project  2>/dev/null)
    ok "GCP account  ${GACCT}"
    ok "GCP project  ${GPROJ}"
  else
    fail "gcloud auth failed — run: gcloud auth login && gcloud auth application-default login"
  fi

  # ── Fly.io credentials ───────────────────────────────────────────────────────
  hdr "Fly.io credentials"
  if fly auth whoami &>/dev/null; then
    ok "fly auth whoami → $(fly auth whoami)"
  else
    fail "fly auth failed — run: fly auth login"
  fi
fi

# ── Summary ───────────────────────────────────────────────────────────────────
echo ""
echo "──────────────────────────────────────────────────────"
echo "  Passed : ${PASS}"
echo "  Failed : ${FAIL}"
echo "──────────────────────────────────────────────────────"
echo ""

if [[ $FAIL -gt 0 ]]; then
  echo "⚠  Fix the failures above before running the pipeline."
  exit 1
else
  echo "✅  All checks passed."
fi
