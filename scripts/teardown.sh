#!/usr/bin/env bash
# =============================================================================
# teardown.sh — Destroy all agent runtime infrastructure.
#
# Destroys:
#   1. Terraform-managed resources (ECS Fargate, Cloud Run, Secrets Manager)
#   2. Fly.io ephemeral sandbox apps (if any)
#
# Usage: ./scripts/teardown.sh --env staging|production [--fly-app <name>]
# =============================================================================
set -euo pipefail

ENV=""
FLY_APP=""

while [[ $# -gt 0 ]]; do
  case "$1" in
    --env)     ENV="$2";     shift 2 ;;
    --fly-app) FLY_APP="$2"; shift 2 ;;
    *) echo "Unknown flag: $1"; exit 1 ;;
  esac
done

[[ -z "$ENV" ]] && { echo "ERROR: --env required (staging|production)"; exit 1; }

# ── Safety gate ───────────────────────────────────────────────────────────────
echo ""
echo "╔═══════════════════════════════════════════════════════╗"
echo "║   ⚠  TEARDOWN — THIS WILL DESTROY INFRASTRUCTURE  ⚠  ║"
echo "╠═══════════════════════════════════════════════════════╣"
echo "║  Environment  : ${ENV}"
echo "║  Fly.io app   : ${FLY_APP:-"(none)"}"
echo "╚═══════════════════════════════════════════════════════╝"
echo ""

if [[ "$ENV" == "production" ]]; then
  echo "⛔  Refusing to auto-tear down PRODUCTION."
  echo "    If you really mean this, delete this guard and re-run."
  exit 1
fi

read -r -p "Type the environment name to confirm [${ENV}]: " CONFIRM
if [[ "$CONFIRM" != "$ENV" ]]; then
  echo "Confirmation mismatch. Aborting."
  exit 1
fi

# ── Terraform destroy ─────────────────────────────────────────────────────────
echo ""
echo "→ Running: terraform destroy -auto-approve -var='environment=${ENV}'"
pushd terraform >/dev/null
  terraform init -input=false -no-color
  terraform destroy \
    -auto-approve \
    -var="environment=${ENV}" \
    -no-color
popd >/dev/null
echo "  ✓ Terraform resources destroyed."

# ── Fly.io cleanup ────────────────────────────────────────────────────────────
if [[ -n "$FLY_APP" ]]; then
  echo ""
  echo "→ Destroying Fly.io app: ${FLY_APP}"
  fly apps destroy "$FLY_APP" --yes
  echo "  ✓ Fly.io app ${FLY_APP} destroyed."
fi

echo ""
echo "✅  Teardown complete for environment: ${ENV}"
