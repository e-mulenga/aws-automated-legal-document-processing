variable "function_names" {
  type = map(string)
}

variable "role_arns" {
  type = map(string)
}

variable "zip_path" {
  type = string
}

variable "zip_hash" {
  type = string
}

variable "environment" {
  type    = map(string)
  default = {}
}

variable "log_retention_days" {
  type    = number
  default = 90
}

variable "kms_key_arn" {
  type    = string
  default = null
}

variable "enable_xray" {
  type    = bool
  default = true
}

variable "name_prefix" {
  type = string
}

variable "account_id" {
  type = string
}

variable "region" {
  type = string
}

variable "partition" {
  type    = string
  default = "aws"
}

variable "kms_key_arn_lambda" {
  type    = string
  default = null
}

variable "enable_opensearch" {
  type    = bool
  default = false
}

variable "endpoint_mode" {
  type    = string
  default = "vpc"
}

variable "domain_name" {
  type = string
}

variable "instance_type" {
  type    = string
  default = "t3.small.search"
}

variable "instance_count" {
  type    = number
  default = 2
}

variable "volume_gb" {
  type    = number
  default = 20
}

variable "vpc_id" {
  type = string
}

variable "subnet_ids" {
  type = list(string)
}

variable "search_role_arns" {
  type        = map(string)
  description = "IAM roles allowed to call the domain (index_document, search_api)."
}

variable "athena_results_bucket_name" {
  type = string
}

variable "audit_bucket_name" {
  type = string
}

variable "analytics_kms_key_arn" {
  type    = string
  default = null
}

variable "queries_dir" {
  type = string
}

variable "force_destroy" {
  type    = bool
  default = false
}
variable "api_id" {
  type = string
}

variable "api_execution_arn" {
  type = string
}

variable "authorizer_id" {
  type = string
}
