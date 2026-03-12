# ============================================================
# Core
# ============================================================

variable "environment" {
  description = "Deployment environment — controls scaling, deletion protection, and secret retention."
  type        = string
  validation {
    condition     = contains(["staging", "production"], var.environment)
    error_message = "environment must be 'staging' or 'production'."
  }
}

variable "aws_region" {
  description = "AWS region for ECS and Secrets Manager resources."
  type        = string
  default     = "us-east-1"
}

variable "gcp_project_id" {
  description = "GCP project ID for Cloud Run and Secret Manager resources."
  type        = string
}

variable "gcp_region" {
  description = "GCP region for Cloud Run services."
  type        = string
  default     = "us-central1"
}

# ============================================================
# Agent identity
# ============================================================

variable "agent_name" {
  description = "Short name for this agent type (e.g. 'trade-analyzer', 'market-watcher'). Used in all resource names."
  type        = string
  validation {
    condition     = can(regex("^[a-z][a-z0-9-]{1,28}[a-z0-9]$", var.agent_name))
    error_message = "agent_name must be lowercase alphanumeric + hyphens, 3-30 characters."
  }
}

variable "image_uri" {
  description = "Full OCI image URI for the agent container including tag or digest. Example: 123456789.dkr.ecr.us-east-1.amazonaws.com/my-agent:sha256-abc123"
  type        = string
}

# ============================================================
# Networking (AWS)
# ============================================================

variable "vpc_id" {
  description = "ID of the existing VPC where ECS tasks will run."
  type        = string
}

variable "private_subnet_ids" {
  description = "List of private subnet IDs for ECS task placement (multi-AZ recommended)."
  type        = list(string)
}

# ============================================================
# ECS / Compute
# ============================================================

variable "cpu" {
  description = "CPU units for the ECS task definition (256=0.25vCPU, 512=0.5vCPU, 1024=1vCPU)."
  type        = number
  default     = 512
  validation {
    condition     = contains([256, 512, 1024, 2048, 4096], var.cpu)
    error_message = "cpu must be one of: 256, 512, 1024, 2048, 4096."
  }
}

variable "memory_mb" {
  description = "Memory in MB for the ECS task definition."
  type        = number
  default     = 1024
}

variable "ecs_desired_count" {
  description = "Desired number of ECS tasks to maintain."
  type        = number
  default     = 1
}

variable "ecs_min_count" {
  description = "Minimum ECS task count for auto-scaling."
  type        = number
  default     = 1
}

variable "ecs_max_count" {
  description = "Maximum ECS task count for auto-scaling."
  type        = number
  default     = 10
}

variable "container_port" {
  description = "Port the agent container listens on. Set to null for agents with no inbound HTTP traffic."
  type        = number
  default     = null
}

variable "health_check_command" {
  description = "ECS health check command. Override for agents without HTTP health endpoints."
  type        = list(string)
  default     = ["CMD-SHELL", "curl -sf http://localhost:8080/health || exit 1"]
}

# ============================================================
# Cloud Run
# ============================================================

variable "cloud_run_cpu_limit" {
  description = "CPU limit for Cloud Run container (e.g. '1000m', '2000m')."
  type        = string
  default     = "1000m"
}

variable "cloud_run_memory_limit" {
  description = "Memory limit for Cloud Run container (e.g. '512Mi', '1Gi')."
  type        = string
  default     = "1Gi"
}

variable "cloud_run_min_instances" {
  description = "Minimum Cloud Run instances. Use 1 for production (no cold start), 0 for sandbox/staging."
  type        = number
  default     = 1
}

variable "cloud_run_max_instances" {
  description = "Maximum Cloud Run instances."
  type        = number
  default     = 10
}

variable "cloud_run_timeout_seconds" {
  description = "Cloud Run request timeout in seconds (max 3600)."
  type        = number
  default     = 300
}

variable "cloud_run_health_check_path" {
  description = "HTTP path for Cloud Run startup and liveness probes."
  type        = string
  default     = "/health"
}

variable "cloud_run_invoker_service_accounts" {
  description = "List of GCP service account emails allowed to invoke this Cloud Run service."
  type        = list(string)
  default     = []
}

# ============================================================
# Secrets / Config
# ============================================================

variable "kms_key_arn" {
  description = "ARN of the KMS key used to encrypt ECS secrets and CloudWatch Logs."
  type        = string
  default     = null
}

variable "agent_env_vars" {
  description = "Plain environment variables to inject into the agent container (not sensitive)."
  type        = map(string)
  default     = {}
}

variable "tenant_ids" {
  description = "List of tenant IDs. A Secrets Manager secret is created per tenant under /env/agent/tenant-id."
  type        = list(string)
  default     = []
}

# ============================================================
# Observability
# ============================================================

variable "log_retention_days" {
  description = "CloudWatch Logs and Cloud Logging retention period in days."
  type        = number
  default     = 30
}
