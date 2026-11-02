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

variable "region" {
  type = string
}

variable "ingest_queue_arn" {
  type = string
}

variable "mfa_configuration" {
  type    = string
  default = "OPTIONAL"
}

variable "deletion_protection" {
  type    = bool
  default = true
}

variable "throttle_rate_limit" {
  type    = number
  default = 50
}

variable "throttle_burst_limit" {
  type    = number
  default = 100
}

variable "ingest_max_concurrency" {
  type    = number
  default = 5
}
