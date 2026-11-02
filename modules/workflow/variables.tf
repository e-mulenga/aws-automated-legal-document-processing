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

variable "function_arns" {
  type = map(string)
}

variable "state_machine_name" {
  type = string
}

variable "sfn_role_arn" {
  type = string
}

variable "review_queue_url" {
  type = string
}

variable "max_review_age_hours" {
  type    = number
  default = 72
}

variable "textract_timeout_seconds" {
  type    = number
  default = 3600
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
