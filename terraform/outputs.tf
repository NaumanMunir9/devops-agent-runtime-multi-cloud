# ---- ECS outputs ----

output "ecs_cluster_name" {
  description = "ECS cluster name."
  value       = module.ecs_agent.cluster_name
}

output "ecs_service_name" {
  description = "ECS service name — use with aws ecs update-service for deployments."
  value       = module.ecs_agent.service_name
}

output "ecs_task_definition_arn" {
  description = "Current ECS task definition ARN."
  value       = module.ecs_agent.task_definition_arn
}

output "ecs_cloudwatch_log_group" {
  description = "CloudWatch Logs group for ECS agent tasks."
  value       = module.ecs_agent.cloudwatch_log_group
}

# ---- Cloud Run outputs ----

output "cloud_run_url" {
  description = "Cloud Run service URL (internal ingress — use VPC connector or authorized SA to invoke)."
  value       = module.cloud_run_agent.service_url
}

output "cloud_run_service_name" {
  description = "Cloud Run service name."
  value       = module.cloud_run_agent.service_name
}

output "cloud_run_service_account_email" {
  description = "GCP service account email used by the Cloud Run agent."
  value       = module.cloud_run_agent.service_account_email
}

# ---- Secrets outputs ----

output "aws_base_secret_arn" {
  description = "AWS Secrets Manager ARN for the agent's base config. Populate with JSON after deploy."
  value       = module.secrets.aws_base_secret_arn
  sensitive   = true
}

output "gcp_base_secret_name" {
  description = "GCP Secret Manager secret name for the agent's base config."
  value       = module.secrets.gcp_base_secret_name
}

# ---- Next steps heredoc ----

output "next_steps" {
  description = "Post-deploy actions."
  value       = <<-EOT

  ===== Agent Runtime Deployed =====

  ECS cluster  : ${module.ecs_agent.cluster_name}
  ECS service  : ${module.ecs_agent.service_name}
  Cloud Run    : ${module.cloud_run_agent.service_url}

  1. Populate the base secret with your agent's runtime config:
     aws secretsmanager put-secret-value \
       --secret-id ${module.secrets.aws_base_secret_arn} \
       --secret-string '{"API_KEY":"...","DB_URL":"..."}'

  2. Trigger a deployment with a new image:
     ./scripts/deploy-agent.sh \
       --agent-name ${var.agent_name} \
       --image-uri <new-image-uri> \
       --target ecs

  3. Watch ECS service stabilize:
     aws ecs wait services-stable \
       --cluster ${module.ecs_agent.cluster_name} \
       --services ${module.ecs_agent.service_name}

  EOT
}
