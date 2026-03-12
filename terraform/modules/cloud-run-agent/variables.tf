variable "name_prefix"       { type = string }
variable "agent_name"        { type = string }
variable "environment"       { type = string }
variable "gcp_project_id"   { type = string }
variable "gcp_region"       { type = string }
variable "image_uri"        { type = string }
variable "cpu_limit"        { type = string; default = "1000m" }
variable "memory_limit"     { type = string; default = "1Gi" }
variable "min_instances"    { type = number; default = 1 }
variable "max_instances"    { type = number; default = 10 }
variable "timeout_seconds"  { type = number; default = 300 }
variable "health_check_path" { type = string; default = "/health" }
variable "log_retention_days" { type = number; default = 30 }
variable "plain_env_vars"   { type = map(string); default = {} }

variable "invoker_service_accounts" {
  type    = list(string)
  default = []
}

variable "secret_env_vars" {
  description = "Map of ENV_VAR_NAME → { secret_id, version } for GCP Secret Manager injection."
  type = map(object({
    secret_id = string
    version   = string
  }))
  default = {}
}
