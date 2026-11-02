variable "topic_names" {
  type = map(string)
}

variable "account_id" {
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

variable "emails" {
  type    = list(string)
  default = []
}
