variable "name_prefix" {
  type = string
}

variable "partition" {
  type    = string
  default = "aws"
}

variable "kms_key_arn" {
  type    = string
  default = null
}

variable "kms_key_arn_dr" {
  type    = string
  default = null
}

variable "enable_cross_region_copy" {
  type    = bool
  default = false
}

variable "retention_days" {
  type    = number
  default = 35
}

variable "resource_arns" {
  type = list(string)
}
