# ============================================================
# Variables — foundational values (VPCs, subnets, log buckets, org
# metadata, key strategy) are NOT variables: they come from the
# Landing Zone remote state (see locals.tf).
# ============================================================

# ---- Identity & naming --------------------------------------
variable "project_name" {
  type        = string
  description = "Short project name used in resource naming."
  default     = "doculaw"
  validation {
    condition     = can(regex("^[a-z0-9-]{3,16}$", var.project_name))
    error_message = "3-16 lowercase alphanumerics or hyphens."
  }
}

variable "environment" {
  type        = string
  description = "Deployment environment."
  validation {
    condition     = contains(["dev", "stage", "prod"], var.environment)
    error_message = "Must be dev, stage or prod."
  }
}

variable "owner" {
  type    = string
  default = "Platform Engineering"
}

variable "cost_center" {
  type    = string
  default = "LEGALTECH001"
}

# ---- Regions ---------------------------------------------------
variable "primary_region" {
  type    = string
  default = "af-south-1"
  validation {
    condition     = var.primary_region == "af-south-1"
    error_message = "Approved primary region is af-south-1."
  }
}

variable "dr_region" {
  type    = string
  default = "eu-west-1"
  validation {
    condition     = var.dr_region == "eu-west-1"
    error_message = "Approved DR region is eu-west-1."
  }
}

variable "textract_region" {
  type        = string
  description = "Region used for Amazon Textract calls and the transient staging bucket."
  default     = "eu-west-1"
  validation {
    condition     = contains(["af-south-1", "eu-west-1"], var.textract_region)
    error_message = "Only approved regions (af-south-1, eu-west-1) may be used."
  }
}

variable "data_residency_cross_region_processing_approved" {
  type        = bool
  description = "Set true only after legal/privacy approval that document pages may be processed in textract_region when it differs from primary_region."
  default     = false
}

# ---- Landing Zone remote state ---------------------------------
variable "landing_zone_state_bucket" {
  type        = string
  description = "S3 bucket holding the Landing Zone Terraform state."
}

variable "landing_zone_state_key" {
  type        = string
  description = "S3 key of the Landing Zone Terraform state."
}

variable "landing_zone_state_region" {
  type        = string
  description = "Region of the Landing Zone state bucket."
}

variable "expected_landing_zone_contract_version" {
  type    = string
  default = "2"
}

variable "kms_key_domains" {
  type        = map(string)
  description = "Maps this workload's encryption purposes to keys in the Landing Zone shared_kms_keys output (used when key_strategy is not aws-managed)."
  default = {
    documents = "s3"
    workload  = "s3" # DynamoDB, SQS, SNS, Lambda, logs (LZ has no general-purpose domain yet)
    ai        = "ai"
    analytics = "analytics"
    backup    = "backup"
  }
}

# ---- Feature flags ---------------------------------------------
variable "enable_malware_scanning" {
  type        = bool
  description = "GuardDuty Malware Protection for S3 on the intake bucket."
  default     = true
}

variable "enable_comprehend" {
  type        = bool
  description = "Allow the classifier to call a Comprehend custom classification endpoint (not created here)."
  default     = false
}

variable "comprehend_endpoint_arn" {
  type    = string
  default = ""
}

variable "enable_bedrock" {
  type        = bool
  description = "Optional Bedrock enrichment, limited to the Landing Zone approved-models policy and guardrail."
  default     = false
}

variable "bedrock_model_id" {
  type    = string
  default = ""
}

variable "enable_opensearch" {
  type        = bool
  description = "Managed OpenSearch Service domain for full-text search. Off = DynamoDB metadata search only."
  default     = false
}

variable "opensearch_endpoint_mode" {
  type        = string
  description = "vpc places the domain and search Lambdas in Landing Zone private subnets (needs NAT/endpoints); public-iam uses an IAM-signed public endpoint."
  default     = "vpc"
  validation {
    condition     = contains(["vpc", "public-iam"], var.opensearch_endpoint_mode)
    error_message = "vpc or public-iam."
  }
}

variable "opensearch_instance_type" {
  type    = string
  default = "t3.small.search"
}

variable "opensearch_instance_count" {
  type    = number
  default = 2
}

variable "opensearch_volume_gb" {
  type    = number
  default = 20
}

variable "enable_replication" {
  type        = bool
  description = "Cross-region S3 replication to eu-west-1 (requires Landing Zone CMKs + approved data residency)."
  default     = false
}

variable "enable_object_lock" {
  type        = bool
  description = "S3 Object Lock on the legal-hold and audit buckets (bucket-creation-time setting)."
  default     = false
}

variable "object_lock_mode" {
  type    = string
  default = "GOVERNANCE"
  validation {
    condition     = contains(["GOVERNANCE", "COMPLIANCE"], var.object_lock_mode)
    error_message = "GOVERNANCE or COMPLIANCE."
  }
}

variable "object_lock_retention_days" {
  type    = number
  default = 365
}

variable "enable_backup" {
  type    = bool
  default = true
}

variable "backup_retention_days" {
  type    = number
  default = 35
}

variable "enable_backup_cross_region_copy" {
  type    = bool
  default = false
}

variable "enable_central_access_logging" {
  type        = bool
  description = "S3 server access logs to the Landing Zone access-log bucket. Requires that bucket to be in the same region as the workload buckets (checked at plan time)."
  default     = false
}

variable "enable_xray" {
  type    = bool
  default = true
}

variable "enable_event_archive" {
  type    = bool
  default = false
}

variable "enable_deletion_protection" {
  type        = bool
  description = "DynamoDB deletion protection and S3 force_destroy=false. Always true in prod."
  default     = true
}

# ---- Processing behaviour ----------------------------------------
variable "max_upload_bytes" {
  type    = number
  default = 52428800 # 50 MiB
}

variable "allowed_extensions" {
  type        = list(string)
  description = "Extensions accepted for automated extraction (Textract supports PDF, PNG, JPEG, TIFF)."
  default     = ["pdf", "png", "jpg", "jpeg", "tif", "tiff"]
}

variable "textract_features" {
  type    = list(string)
  default = ["TABLES", "FORMS", "SIGNATURES"]
}

variable "classification_confidence_threshold" {
  type    = number
  default = 0.85
}

variable "extraction_confidence_threshold" {
  type    = number
  default = 0.80
}

variable "max_review_age_hours" {
  type    = number
  default = 72
}

variable "upload_url_ttl_seconds" {
  type    = number
  default = 300
}

variable "download_url_ttl_seconds" {
  type    = number
  default = 120
}

variable "malware_scan_max_attempts" {
  type    = number
  default = 30 # x 10s wait
}

variable "textract_timeout_seconds" {
  type    = number
  default = 3600
}

variable "ingest_max_concurrency" {
  type        = number
  description = "Max concurrent ingest Lambda invocations (cost and Textract-quota control)."
  default     = 5
}

# ---- Retention & lifecycle (values need business + legal approval) ----
variable "ia_transition_days" {
  type    = number
  default = 90
}

variable "glacier_transition_days" {
  type    = number
  default = 365
}

variable "quarantine_expiry_days" {
  type    = number
  default = 90
}

variable "failed_expiry_days" {
  type    = number
  default = 60
}

variable "exports_expiry_days" {
  type    = number
  default = 7
}

variable "noncurrent_version_days" {
  type    = number
  default = 365
}

# ---- Authentication ------------------------------------------------
variable "cognito_mfa_configuration" {
  type    = string
  default = "OPTIONAL"
  validation {
    condition     = contains(["OFF", "OPTIONAL", "ON"], var.cognito_mfa_configuration)
    error_message = "OFF, OPTIONAL or ON."
  }
}

variable "api_throttle_rate_limit" {
  type    = number
  default = 50
}

variable "api_throttle_burst_limit" {
  type    = number
  default = 100
}

# ---- Observability & notification ---------------------------------------
variable "log_retention_days" {
  type    = number
  default = 90
}

variable "notification_emails" {
  type        = list(string)
  description = "Operational notification recipients. Keep real addresses out of git (use an untracked *.auto.tfvars)."
  default     = []
}

variable "monthly_budget_usd" {
  type    = number
  default = 0 # 0 disables the budget
}
