variable "name_prefix" {
  type = string
}

variable "event_bus_name" {
  type = string
}

variable "intake_bucket_name" {
  type = string
}

variable "ingest_queue_arn" {
  type = string
}

variable "events_dlq_arn" {
  type = string
}

variable "security_topic_arn" {
  type = string
}

variable "alerts_topic_arn" {
  type = string
}

variable "events_topic_arn" {
  type = string
}

variable "state_machine_arn" {
  type = string
}

variable "enable_archive" {
  type    = bool
  default = false
}
