variable "environment"      { type = string }
variable "agent_name"       { type = string }
variable "tenant_ids"       { type = list(string); default = [] }
variable "aws_kms_key_arn"  { type = string; default = null }
variable "gcp_project_id"   { type = string }
