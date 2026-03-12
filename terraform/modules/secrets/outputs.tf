output "aws_base_secret_arn" {
  description = "ARN of the AWS Secrets Manager base secret. Pass to ECS task execution role policy."
  value       = aws_secretsmanager_secret.base.arn
  sensitive   = true
}

output "aws_all_secret_arns" {
  description = "All AWS secret ARNs (base + per-tenant). Used to scope the ECS task execution role policy."
  value = concat(
    [aws_secretsmanager_secret.base.arn],
    [for s in aws_secretsmanager_secret.tenant : s.arn]
  )
  sensitive = true
}

output "gcp_base_secret_name" {
  description = "GCP Secret Manager secret name for the agent's base config."
  value       = google_secret_manager_secret.base.secret_id
}

output "gcp_secret_env_map" {
  description = "Map of ENV_VAR_NAME → {secret_id, version} for Cloud Run secret_env_vars input."
  value = {
    AGENT_SECRET = {
      secret_id = google_secret_manager_secret.base.secret_id
      version   = "latest"
    }
  }
}
