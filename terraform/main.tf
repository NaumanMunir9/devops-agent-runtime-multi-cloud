locals {
  name_prefix = "${var.agent_name}-${var.environment}"
}

# ============================================================
# Secrets module — must run before ECS (produces secret_arns)
# ============================================================

module "secrets" {
  source = "./modules/secrets"

  environment    = var.environment
  agent_name     = var.agent_name
  tenant_ids     = var.tenant_ids
  kms_key_arn    = var.kms_key_arn
  gcp_project_id = var.gcp_project_id
}

# ============================================================
# ECS Fargate — primary production runtime
# ============================================================

module "ecs_agent" {
  source = "./modules/ecs-agent"

  name_prefix          = local.name_prefix
  agent_name           = var.agent_name
  environment          = var.environment
  aws_region           = var.aws_region
  vpc_id               = var.vpc_id
  private_subnet_ids   = var.private_subnet_ids
  image_uri            = var.image_uri
  cpu                  = var.cpu
  memory_mb            = var.memory_mb
  desired_count        = var.ecs_desired_count
  min_count            = var.ecs_min_count
  max_count            = var.ecs_max_count
  container_port       = var.container_port
  health_check_command = var.health_check_command
  kms_key_arn          = var.kms_key_arn
  log_retention_days   = var.log_retention_days
  agent_env_vars       = var.agent_env_vars

  # Pass base secret ARN from secrets module; agent reads it via execution role
  base_secret_arn = module.secrets.aws_base_secret_arn
  secret_arns     = module.secrets.aws_all_secret_arns

  # ECS depends on secrets being created first (secret ARNs referenced in task def)
  depends_on = [module.secrets]
}

# ============================================================
# Cloud Run v2 — serverless dispatch runtime
# ============================================================

module "cloud_run_agent" {
  source = "./modules/cloud-run-agent"

  name_prefix         = local.name_prefix
  agent_name          = var.agent_name
  environment         = var.environment
  gcp_project_id      = var.gcp_project_id
  gcp_region          = var.gcp_region
  image_uri           = var.image_uri
  cpu_limit           = var.cloud_run_cpu_limit
  memory_limit        = var.cloud_run_memory_limit
  min_instances       = var.cloud_run_min_instances
  max_instances       = var.cloud_run_max_instances
  timeout_seconds     = var.cloud_run_timeout_seconds
  health_check_path   = var.cloud_run_health_check_path
  invoker_service_accounts = var.cloud_run_invoker_service_accounts
  log_retention_days  = var.log_retention_days
  plain_env_vars      = var.agent_env_vars

  # Maps of { ENV_VAR_NAME = { secret_id, version } } from secrets module
  secret_env_vars = module.secrets.gcp_secret_env_map

  depends_on = [module.secrets]
}
