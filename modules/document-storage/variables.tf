variable "name_prefix" {
  type = string
}

variable "bucket_names" {
  type        = map(string)
  description = "Stage => bucket name for the 8 workload buckets."
}

variable "kms_key_arn" {
  type        = string
  description = "Landing Zone CMK (prod). Null => AWS-managed aws/s3."
  default     = null
}

variable "kms_key_arn_dr" {
  type    = string
  default = null
}

variable "force_destroy" {
  type    = bool
  default = false
}

variable "enable_object_lock" {
  type    = bool
  default = false
}

variable "object_lock_mode" {
  type    = string
  default = "GOVERNANCE"
}

variable "object_lock_retention_days" {
  type    = number
  default = 365
}

variable "enable_replication" {
  type    = bool
  default = false
}

variable "access_log_bucket_name" {
  type        = string
  description = "Landing Zone access-log bucket (same-region only). Null disables server access logging."
  default     = null
}

variable "ia_transition_days" {
  type = number
}

variable "glacier_transition_days" {
  type = number
}

variable "quarantine_expiry_days" {
  type = number
}

variable "failed_expiry_days" {
  type = number
}

variable "exports_expiry_days" {
  type = number
}

variable "noncurrent_version_days" {
  type = number
}
