# ============================================================
# AWS Secrets Manager — per-agent, per-tenant hierarchy
# Schema: /{environment}/{agent-name}/{tenant-id}
# ============================================================

# Base secret — defaults for all tenants
resource "aws_secretsmanager_secret" "base" {
  name        = "/${var.environment}/${var.agent_name}/default"
  description = "Base runtime config for ${var.agent_name} agent in ${var.environment}. JSON format."
  kms_key_id  = var.aws_kms_key_arn

  # Longer recovery window in production — accidental deletes recoverable
  recovery_window_in_days = var.environment == "production" ? 30 : 7
}

# Per-tenant secrets — override or extend the base config
resource "aws_secretsmanager_secret" "tenant" {
  for_each = toset(var.tenant_ids)

  name        = "/${var.environment}/${var.agent_name}/${each.value}"
  description = "Tenant-specific config for ${var.agent_name} / tenant ${each.value}."
  kms_key_id  = var.aws_kms_key_arn

  recovery_window_in_days = var.environment == "production" ? 30 : 7
}

# ============================================================
# GCP Secret Manager — mirrors the AWS hierarchy
# ============================================================

resource "google_secret_manager_secret" "base" {
  project   = var.gcp_project_id
  secret_id = "${var.environment}-${var.agent_name}-default"

  replication {
    auto {} # Automatic multi-region replication
  }

  labels = {
    agent      = var.agent_name
    env        = var.environment
    managed-by = "terraform"
  }
}

resource "google_secret_manager_secret" "tenant" {
  for_each = toset(var.tenant_ids)

  project   = var.gcp_project_id
  secret_id = "${var.environment}-${var.agent_name}-${each.value}"

  replication {
    auto {}
  }

  labels = {
    agent      = var.agent_name
    tenant     = each.value
    env        = var.environment
    managed-by = "terraform"
  }
}
