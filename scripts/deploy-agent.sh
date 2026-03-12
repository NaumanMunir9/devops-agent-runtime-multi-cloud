#!/usr/bin/env bash
# =============================================================================
# deploy-agent.sh — Deploy a containerized AI agent to one or all runtimes.
#
# Usage:
#   ./scripts/deploy-agent.sh \
#     --agent-name  trade-analyzer \
#     --image-uri   123456789012.dkr.ecr.us-east-1.amazonaws.com/agents/trade-analyzer:sha-abc123 \
#     --target      ecs|cloud-run|fly|all \
#     --env         staging|production
# =============================================================================
set -euo pipefail

# ── Defaults ──────────────────────────────────────────────────────────────────
TARGET="all"
ENV="staging"
AGENT_NAME=""
IMAGE_URI=""

# ── Parse args ────────────────────────────────────────────────────────────────
while [[ $# -gt 0 ]]; do
  case "$1" in
    --agent-name)  AGENT_NAME="$2"; shift 2 ;;
    --image-uri)   IMAGE_URI="$2";  shift 2 ;;
    --target)      TARGET="$2";     shift 2 ;;
    --env)         ENV="$2";        shift 2 ;;
    *) echo "Unknown flag: $1"; exit 1 ;;
  esac
done

[[ -z "$AGENT_NAME" ]] && { echo "ERROR: --agent-name required"; exit 1; }
[[ -z "$IMAGE_URI"  ]] && { echo "ERROR: --image-uri required";  exit 1; }

NAME_PREFIX="${AGENT_NAME}-${ENV}"

echo ""
echo "┌─────────────────────────────────────────────────────┐"
echo "│  Agent Runtime Deployer                             │"
echo "├─────────────────────────────────────────────────────┤"
echo "│  agent   : ${AGENT_NAME}"
echo "│  image   : ${IMAGE_URI}"
echo "│  target  : ${TARGET}"
echo "│  env     : ${ENV}"
echo "└─────────────────────────────────────────────────────┘"
echo ""

# ── ECS Fargate deploy ────────────────────────────────────────────────────────
deploy_ecs() {
  echo "→ [ECS] Deploying ${AGENT_NAME} to ECS Fargate (${ENV})…"

  AWS_REGION="${AWS_REGION:-us-east-1}"
  CLUSTER="${NAME_PREFIX}-cluster"
  SERVICE="${NAME_PREFIX}-service"

  # Fetch current task definition
  TASK_DEF_ARN=$(aws ecs describe-services \
    --cluster "$CLUSTER" \
    --services "$SERVICE" \
    --region "$AWS_REGION" \
    --query "services[0].taskDefinition" \
    --output text)

  # Pull current task def JSON, swap the image, strip read-only keys
  NEW_TASK_DEF=$(aws ecs describe-task-definition \
    --task-definition "$TASK_DEF_ARN" \
    --region "$AWS_REGION" \
    --query "taskDefinition" |
    jq --arg IMAGE "$IMAGE_URI" \
      'del(.taskDefinitionArn,.revision,.status,.requiresAttributes,.compatibilities,.registeredAt,.registeredBy) |
       .containerDefinitions[0].image = $IMAGE')

  # Register updated task definition
  NEW_ARN=$(aws ecs register-task-definition \
    --region "$AWS_REGION" \
    --cli-input-json "$NEW_TASK_DEF" \
    --query "taskDefinition.taskDefinitionArn" \
    --output text)
  echo "  ✓ Registered task definition: ${NEW_ARN}"

  # Update service to use new task def
  aws ecs update-service \
    --cluster "$CLUSTER" \
    --service "$SERVICE" \
    --task-definition "$NEW_ARN" \
    --region "$AWS_REGION" \
    --force-new-deployment >/dev/null
  echo "  ✓ Service update triggered — waiting for stable…"

  aws ecs wait services-stable \
    --cluster "$CLUSTER" \
    --services "$SERVICE" \
    --region "$AWS_REGION"
  echo "  ✓ [ECS] ${NAME_PREFIX} is stable."
}

# ── Cloud Run deploy ──────────────────────────────────────────────────────────
deploy_cloud_run() {
  echo "→ [Cloud Run] Deploying ${AGENT_NAME} to Cloud Run v2 (${ENV})…"

  GCP_PROJECT="${GCP_PROJECT_ID:?GCP_PROJECT_ID env var required}"
  GCP_REGION="${GCP_REGION:-us-central1}"

  gcloud run deploy "${NAME_PREFIX}" \
    --image       "$IMAGE_URI" \
    --region      "$GCP_REGION" \
    --project     "$GCP_PROJECT" \
    --platform    managed \
    --no-allow-unauthenticated \
    --quiet

  URL=$(gcloud run services describe "${NAME_PREFIX}" \
    --region  "$GCP_REGION" \
    --project "$GCP_PROJECT" \
    --format  "value(status.url)" 2>/dev/null || echo "(no URL)")
  echo "  ✓ [Cloud Run] ${NAME_PREFIX} deployed → ${URL}"
}

# ── Fly.io deploy ─────────────────────────────────────────────────────────────
deploy_fly() {
  echo "→ [Fly.io] Deploying ${AGENT_NAME} to Fly.io sandbox…"

  FLY_APP="${FLY_APP_NAME:-"${AGENT_NAME}-sandbox"}"

  # Create the app if it doesn't exist yet
  fly apps list --json | jq -e ".[] | select(.Name == \"${FLY_APP}\")" >/dev/null 2>&1 ||
    fly apps create "${FLY_APP}" --org personal

  fly deploy \
    --app   "$FLY_APP" \
    --image "$IMAGE_URI" \
    --config fly.toml \
    --ha=false

  echo "  ✓ [Fly.io] ${FLY_APP} deployed."
}

# ── Dispatch ──────────────────────────────────────────────────────────────────
case "$TARGET" in
  ecs)        deploy_ecs ;;
  cloud-run)  deploy_cloud_run ;;
  fly)        deploy_fly ;;
  all)
    deploy_ecs
    deploy_cloud_run
    deploy_fly
    ;;
  *)
    echo "ERROR: --target must be ecs|cloud-run|fly|all"
    exit 1
    ;;
esac

echo ""
echo "✅  Deploy complete: ${AGENT_NAME} @ ${IMAGE_URI}"
