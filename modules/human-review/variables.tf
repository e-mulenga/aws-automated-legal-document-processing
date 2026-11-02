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

variable "review_queue_arn" {
  type = string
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
