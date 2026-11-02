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
  type        = string
  description = "Key for log groups and Lambda environment encryption (null = service defaults)."
  default     = null
}

variable "enable_xray" {
  type    = bool
  default = true
}

variable "rules_version" {
  type    = string
  default = "2026.1"
}
