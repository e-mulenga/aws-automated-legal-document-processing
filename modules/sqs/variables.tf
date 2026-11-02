variable "queue_names" {
  type = map(string)
}

variable "kms_key_arn" {
  type    = string
  default = null
}

variable "intake_rule_arn" {
  type        = string
  description = "ARN of the EventBridge rule allowed to send to the ingest queue."
}
