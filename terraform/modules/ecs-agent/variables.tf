variable "name_prefix"          { type = string }
variable "agent_name"           { type = string }
variable "environment"          { type = string }
variable "aws_region"           { type = string }
variable "vpc_id"               { type = string }
variable "private_subnet_ids"   { type = list(string) }
variable "image_uri"            { type = string }
variable "cpu"                  { type = number; default = 512 }
variable "memory_mb"            { type = number; default = 1024 }
variable "desired_count"        { type = number; default = 1 }
variable "min_count"            { type = number; default = 1 }
variable "max_count"            { type = number; default = 10 }
variable "container_port"       { type = number; default = null }
variable "health_check_command" { type = list(string) }
variable "kms_key_arn"          { type = string; default = null }
variable "log_retention_days"   { type = number; default = 30 }
variable "agent_env_vars"       { type = map(string); default = {} }
variable "base_secret_arn"      { type = string; default = null }
variable "secret_arns"          { type = list(string); default = [] }
