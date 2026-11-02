variable "name_prefix" {
  type = string
}

variable "account_id" {
  type = string
}

variable "partition" {
  type    = string
  default = "aws"
}

variable "function_names" {
  type        = map(string)
  description = "function key => Lambda function name"
}

variable "function_arns" {
  type = map(string)
}

variable "workflow_function_keys" {
  type = list(string)
}

variable "bucket_names" {
  type = map(string)
}

variable "table_arns" {
  type = map(string)
}

variable "queue_arns" {
  type = map(string)
}

variable "topic_arns" {
  type = map(string)
}

variable "state_machine_arn" {
  type = string
}

variable "event_bus_arn" {
  type = string
}

variable "textract_staging_bucket_arn" {
  type = string
}

variable "textract_role_arn" {
  type = string
}

variable "kms_arns" {
  type    = list(string)
  default = []
}

variable "comprehend_endpoint_arn" {
  type    = string
  default = ""
}

variable "bedrock_enabled" {
  type    = bool
  default = false
}

variable "bedrock_approved_models_policy_arn" {
  type    = string
  default = ""
}

variable "opensearch_arn" {
  type    = string
  default = ""
}

variable "vpc_functions" {
  type        = set(string)
  description = "Function keys attached to the VPC (need the VPC access policy)."
  default     = []
}
