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

variable "account_id" {
  type = string
}

variable "staging_bucket_name" {
  type = string
}

variable "topic_name" {
  type = string
}

variable "textract_role_name" {
  type = string
}

variable "staging_kms_key_arn" {
  type        = string
  description = "Key in the Textract region for staging objects/topic. Null = AWS-managed."
  default     = null
}
