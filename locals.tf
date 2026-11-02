locals {
  # ----------------------------------------------------------
  # Landing Zone outputs (authoritative shared infrastructure)
  # ----------------------------------------------------------
  landing_zone_outputs = data.terraform_remote_state.landing_zone.outputs

  primary_network = local.landing_zone_outputs.af_south_1
  dr_network      = local.landing_zone_outputs.eu_west_1

  primary_vpc_id                = local.primary_network.vpc_id
  primary_vpc_cidr              = local.primary_network.vpc_cidr_block
  primary_availability_zones    = local.primary_network.azs
  primary_public_subnet_ids     = local.primary_network.public_subnet_ids
  primary_private_subnet_ids    = local.primary_network.private_subnet_ids
  primary_database_subnet_ids   = local.primary_network.database_subnet_ids
  primary_database_subnet_group = local.primary_network.db_subnet_group
  primary_nat_public_ips        = local.primary_network.nat_public_ips

  dr_vpc_id                = local.dr_network.vpc_id
  dr_vpc_cidr              = local.dr_network.vpc_cidr_block
  dr_availability_zones    = local.dr_network.azs
  dr_public_subnet_ids     = local.dr_network.public_subnet_ids
  dr_private_subnet_ids    = local.dr_network.private_subnet_ids
  dr_database_subnet_ids   = local.dr_network.database_subnet_ids
  dr_database_subnet_group = local.dr_network.db_subnet_group
  dr_nat_public_ips        = local.dr_network.nat_public_ips

  central_log_buckets = local.landing_zone_outputs.log_buckets

  cloudtrail_bucket_name   = local.central_log_buckets.cloudtrail.name
  cloudtrail_bucket_arn    = local.central_log_buckets.cloudtrail.arn
  cloudtrail_bucket_region = local.central_log_buckets.cloudtrail.region

  config_bucket_name   = local.central_log_buckets.config.name
  config_bucket_arn    = local.central_log_buckets.config.arn
  config_bucket_region = local.central_log_buckets.config.region

  guardduty_bucket_name   = local.central_log_buckets.guardduty.name
  guardduty_bucket_arn    = local.central_log_buckets.guardduty.arn
  guardduty_bucket_region = local.central_log_buckets.guardduty.region

  access_logs_bucket_name   = local.central_log_buckets.access_logs.name
  access_logs_bucket_arn    = local.central_log_buckets.access_logs.arn
  access_logs_bucket_region = local.central_log_buckets.access_logs.region

  organization_id  = local.landing_zone_outputs.organization_id
  organization_arn = local.landing_zone_outputs.organization_arn
  key_strategy     = local.landing_zone_outputs.key_strategy
  kms_key_arns     = local.landing_zone_outputs.kms_key_arns # sensitive; never output

  landing_zone_contract_version = local.landing_zone_outputs.contract_schema_version

  # ----------------------------------------------------------
  # Encryption: aws-managed (dev/test) or Landing Zone CMKs (prod)
  # ----------------------------------------------------------
  use_cmk         = local.key_strategy != "aws-managed"
  shared_kms_keys = local.landing_zone_outputs.shared_kms_keys

  kms_arn = {
    for purpose, domain in var.kms_key_domains :
    purpose => local.use_cmk ? try(local.shared_kms_keys[domain].arn, null) : null
  }
  kms_arn_dr = {
    for purpose, domain in var.kms_key_domains :
    purpose => local.use_cmk ? try(local.shared_kms_keys[domain].replica_arn, null) : null
  }
  kms_all_arns = compact(concat(values(local.kms_arn), values(local.kms_arn_dr)))

  # ----------------------------------------------------------
  # Identity, naming, tags
  # ----------------------------------------------------------
  account_id  = data.aws_caller_identity.current.account_id
  partition   = data.aws_partition.current.partition
  name_prefix = "${var.project_name}-${var.environment}"

  tags = {
    Project            = "aws-automated-legal-document-processing"
    Application        = "DocuLaw Document Processing"
    Environment        = var.environment
    ManagedBy          = "Terraform"
    Owner              = var.owner
    CostCenter         = var.cost_center
    DataClassification = "Confidential-Legal"
  }

  # Cross-border processing: Textract region differs from primary
  cross_region_processing = var.textract_region != var.primary_region

  # ----------------------------------------------------------
  # Deterministic names (let modules reference each other without cycles)
  # ----------------------------------------------------------
  bucket_keys = ["intake", "quarantine", "validated", "processed", "failed", "legal-hold", "exports", "audit"]
  bucket_names = merge(
    { for k in local.bucket_keys : k => "${local.name_prefix}-${k}-${local.account_id}" },
    { textract-staging = "${local.name_prefix}-textract-staging-${local.account_id}" }
  )
  s3_arn = { for k, v in local.bucket_names : k => "arn:${local.partition}:s3:::${v}" }

  table_names = {
    documents    = "${local.name_prefix}-documents"
    idempotency  = "${local.name_prefix}-idempotency"
    cases        = "${local.name_prefix}-cases"
    review_tasks = "${local.name_prefix}-review-tasks"
  }
  table_arns = { for k, v in local.table_names : k => "arn:${local.partition}:dynamodb:${var.primary_region}:${local.account_id}:table/${v}" }

  queue_names = {
    ingest     = "${local.name_prefix}-ingest"
    ingest_dlq = "${local.name_prefix}-ingest-dlq"
    review     = "${local.name_prefix}-review"
    review_dlq = "${local.name_prefix}-review-dlq"
    events_dlq = "${local.name_prefix}-events-dlq"
  }
  queue_arns = { for k, v in local.queue_names : k => "arn:${local.partition}:sqs:${var.primary_region}:${local.account_id}:${v}" }
  queue_urls = { for k, v in local.queue_names : k => "https://sqs.${var.primary_region}.amazonaws.com/${local.account_id}/${v}" }

  topic_names = {
    events   = "${local.name_prefix}-events"
    security = "${local.name_prefix}-security"
    alerts   = "${local.name_prefix}-alerts"
  }
  topic_arns = { for k, v in local.topic_names : k => "arn:${local.partition}:sns:${var.primary_region}:${local.account_id}:${v}" }

  intake_rule_arn = "arn:${local.partition}:events:${var.primary_region}:${local.account_id}:rule/${local.name_prefix}-intake-object-created"

  event_bus_name = "${local.name_prefix}-bus"
  event_bus_arn  = "arn:${local.partition}:events:${var.primary_region}:${local.account_id}:event-bus/${local.event_bus_name}"

  state_machine_name = "${local.name_prefix}-document-workflow"
  state_machine_arn  = "arn:${local.partition}:states:${var.primary_region}:${local.account_id}:stateMachine:${local.state_machine_name}"

  function_keys = [
    "upload_api", "download_api", "ingest_trigger", "validate_upload", "check_scan_status",
    "quarantine_document", "register_document", "textract_start", "textract_complete",
    "extraction_postprocess", "classify_document", "validate_metadata", "associate_case",
    "index_document", "finalize_document", "handle_failure", "review_intake", "review_api",
    "review_escalation", "search_api", "legal_hold"
  ]
  function_names = { for k in local.function_keys : k => "${local.name_prefix}-${replace(k, "_", "-")}" }
  function_arns = {
    for k, v in local.function_names :
    k => "arn:${local.partition}:lambda:${k == "textract_complete" ? var.textract_region : var.primary_region}:${local.account_id}:function:${v}"
  }

  textract_topic_name  = "AmazonTextract-${local.name_prefix}-completion"
  textract_role_name   = "${local.name_prefix}-textract-publish"
  opensearch_domain    = "${local.name_prefix}-docs"
  opensearch_arn       = "arn:${local.partition}:es:${var.primary_region}:${local.account_id}:domain/${local.opensearch_domain}"
  opensearch_in_vpc    = var.enable_opensearch && var.opensearch_endpoint_mode == "vpc"
  object_lock_enabled  = var.enable_object_lock
  central_access_log_s = var.enable_central_access_logging ? local.access_logs_bucket_name : null

  # Environment variables shared by every Lambda (names/ARNs only — no secrets)
  lambda_environment = {
    ENVIRONMENT                  = var.environment
    PRIMARY_REGION               = var.primary_region
    TEXTRACT_REGION              = var.textract_region
    LOG_LEVEL                    = var.environment == "prod" ? "INFO" : "DEBUG"
    BUCKET_INTAKE                = local.bucket_names["intake"]
    BUCKET_QUARANTINE            = local.bucket_names["quarantine"]
    BUCKET_VALIDATED             = local.bucket_names["validated"]
    BUCKET_PROCESSED             = local.bucket_names["processed"]
    BUCKET_FAILED                = local.bucket_names["failed"]
    BUCKET_LEGAL_HOLD            = local.bucket_names["legal-hold"]
    BUCKET_EXPORTS               = local.bucket_names["exports"]
    BUCKET_AUDIT                 = local.bucket_names["audit"]
    BUCKET_TEXTRACT_STAGING      = local.bucket_names["textract-staging"]
    TABLE_DOCUMENTS              = local.table_names["documents"]
    TABLE_IDEMPOTENCY            = local.table_names["idempotency"]
    TABLE_CASES                  = local.table_names["cases"]
    TABLE_REVIEW_TASKS           = local.table_names["review_tasks"]
    TOPIC_EVENTS                 = local.topic_arns["events"]
    TOPIC_SECURITY               = local.topic_arns["security"]
    TOPIC_ALERTS                 = local.topic_arns["alerts"]
    EVENT_BUS_NAME               = local.event_bus_name
    STATE_MACHINE_ARN            = local.state_machine_arn
    MAX_UPLOAD_BYTES             = tostring(var.max_upload_bytes)
    ALLOWED_EXTENSIONS           = join(",", var.allowed_extensions)
    TEXTRACT_FEATURES            = join(",", var.textract_features)
    TEXTRACT_SNS_TOPIC_ARN       = "arn:${local.partition}:sns:${var.textract_region}:${local.account_id}:${local.textract_topic_name}"
    TEXTRACT_ROLE_ARN            = "arn:${local.partition}:iam::${local.account_id}:role/${local.textract_role_name}"
    CLASSIFICATION_THRESHOLD     = tostring(var.classification_confidence_threshold)
    EXTRACTION_THRESHOLD         = tostring(var.extraction_confidence_threshold)
    MAX_REVIEW_AGE_HOURS         = tostring(var.max_review_age_hours)
    UPLOAD_URL_TTL               = tostring(var.upload_url_ttl_seconds)
    DOWNLOAD_URL_TTL             = tostring(var.download_url_ttl_seconds)
    MALWARE_SCAN_MAX_ATTEMPTS    = tostring(var.malware_scan_max_attempts)
    ENABLE_OBJECT_LOCK           = tostring(var.enable_object_lock)
    ENABLE_MALWARE_SCANNING      = tostring(var.enable_malware_scanning)
    COMPREHEND_ENDPOINT_ARN      = var.enable_comprehend ? var.comprehend_endpoint_arn : ""
    BEDROCK_MODEL_ID             = var.enable_bedrock ? var.bedrock_model_id : ""
    BEDROCK_GUARDRAIL_ID         = var.enable_bedrock ? try(local.landing_zone_outputs.bedrock_guardrail_id, "") : ""
    BEDROCK_GUARDRAIL_VERSION    = var.enable_bedrock ? try(local.landing_zone_outputs.bedrock_guardrail_version, "") : ""
    OPENSEARCH_ENDPOINT          = "" # overridden for index/search functions when enabled
    OPENSEARCH_REGION            = var.primary_region
    POWERTOOLS_METRICS_NAMESPACE = "DocuLaw/Processing"
  }
}

# ---- Guardrails: fail the plan if the Landing Zone contract does not fit ----
resource "terraform_data" "landing_zone_contract" {
  lifecycle {
    precondition {
      condition     = local.landing_zone_contract_version == var.expected_landing_zone_contract_version
      error_message = "Landing Zone contract_schema_version is '${local.landing_zone_contract_version}', expected '${var.expected_landing_zone_contract_version}'."
    }
    precondition {
      condition     = local.primary_network.region == var.primary_region && local.dr_network.region == var.dr_region
      error_message = "Landing Zone regions (${local.primary_network.region}/${local.dr_network.region}) do not match primary_region/dr_region."
    }
    precondition {
      condition     = var.environment == "dev" || local.use_cmk
      error_message = "stage/prod require Customer Managed Keys, but the Landing Zone key_strategy is 'aws-managed'."
    }
    precondition {
      condition     = !local.use_cmk || alltrue([for p in keys(var.kms_key_domains) : local.kms_arn[p] != null])
      error_message = "key_strategy is CMK but shared_kms_keys lacks an arn for a mapped domain (see var.kms_key_domains). This repo never creates keys — extend the Landing Zone export."
    }
    precondition {
      condition     = !(local.use_cmk && (var.enable_replication || var.enable_backup_cross_region_copy)) || alltrue([for p in ["documents", "workload", "backup"] : local.kms_arn_dr[p] != null])
      error_message = "Replication / backup copy with CMKs needs a DR-region key (shared_kms_keys[domain].replica_arn) for documents, workload and backup."
    }
    precondition {
      condition     = !var.enable_replication || local.use_cmk
      error_message = "enable_replication requires Landing Zone CMKs; objects encrypted with the AWS-managed aws/s3 key are not replicated."
    }
    precondition {
      condition     = !local.cross_region_processing || var.data_residency_cross_region_processing_approved
      error_message = "textract_region (${var.textract_region}) differs from primary_region: set data_residency_cross_region_processing_approved = true only after legal/privacy approval."
    }
    precondition {
      condition     = !var.enable_central_access_logging || local.access_logs_bucket_region == var.primary_region
      error_message = "S3 server access logging needs the target bucket in the same region. The Landing Zone access-log bucket is in ${local.access_logs_bucket_region}, workload buckets are in ${var.primary_region}."
    }
    precondition {
      condition     = var.environment != "prod" || (var.enable_deletion_protection && var.enable_backup)
      error_message = "prod requires enable_deletion_protection and enable_backup."
    }
    precondition {
      condition     = !var.enable_comprehend || var.comprehend_endpoint_arn != ""
      error_message = "enable_comprehend requires comprehend_endpoint_arn."
    }
    precondition {
      condition     = !var.enable_bedrock || (var.bedrock_model_id != "" && try(local.landing_zone_outputs.bedrock_guardrails_enabled, false))
      error_message = "enable_bedrock needs bedrock_model_id and Landing Zone Bedrock guardrails enabled."
    }
  }
}
