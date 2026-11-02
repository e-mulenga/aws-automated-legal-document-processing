variable "name_prefix" {
  type = string
}

variable "region" {
  type = string
}

variable "account_id" {
  type = string
}

variable "alerts_topic_arn" {
  type = string
}

variable "state_machine_arn" {
  type = string
}

variable "api_id" {
  type = string
}

variable "function_names" {
  type        = map(string)
  description = "function key => name (alarms are created per function)."
}

variable "dlq_names" {
  type        = map(string)
  description = "label => DLQ name"
}

variable "age_queue_names" {
  type        = map(string)
  description = "label => queue name for age alarms/dashboard"
}

variable "queue_age_threshold_seconds" {
  type    = number
  default = 900
}

variable "review_backlog_threshold" {
  type    = number
  default = 50
}

variable "opensearch_domain_name" {
  type    = string
  default = null
}

variable "monthly_budget_usd" {
  type    = number
  default = 0
}

variable "budget_emails" {
  type    = list(string)
  default = []
}
