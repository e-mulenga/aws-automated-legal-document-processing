variable "table_names" {
  type = map(string)
}

variable "kms_key_arn" {
  type    = string
  default = null
}

variable "deletion_protection" {
  type    = bool
  default = true
}
