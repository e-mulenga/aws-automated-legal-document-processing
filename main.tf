# ============================================================
# Root composition — DocuLaw intelligent document processing workload.
# Landing Zone resources (VPC, subnets, KMS, central log buckets, org data)
# are CONSUMED via locals.tf; nothing here creates them.
# ============================================================

locals {
  zip_path = data.archive_file.lambda.output_path
  zip_hash = data.archive_file.lambda.output_base64sha256

  workflow_function_keys = [
    "validate_upload", "check_scan_status", "quarantine_document", "register_document",
    "textract_start", "extraction_postprocess", "classify_document", "validate_metadata",
    "associate_case", "index_document", "finalize_document", "handle_failure",
  ]

  # Only search functions may sit in the VPC (OpenSearch VPC mode).
  vpc_functions = local.opensearch_in_vpc ? toset(["index_document", "search_api"]) : toset([])

  bedrock_policy_arn = try(local.landing_zone_outputs.bedrock_approved_models_policy_arn, "")

  backup_resource_arns = concat(
    values(local.table_arns),
    [for k in ["validated", "processed", "legal-hold"] : local.s3_arn[k]]
  )
}

# ---------------- Storage ----------------
module "document_storage" {
  source = "./modules/document-storage"
  providers = {
    aws    = aws
    aws.dr = aws.dr
  }

  name_prefix                = local.name_prefix
  bucket_names               = { for k in local.bucket_keys : k => local.bucket_names[k] }
  kms_key_arn                = local.kms_arn["documents"]
  kms_key_arn_dr             = local.kms_arn_dr["documents"]
  force_destroy              = !var.enable_deletion_protection
  enable_object_lock         = var.enable_object_lock
  object_lock_mode           = var.object_lock_mode
  object_lock_retention_days = var.object_lock_retention_days
  enable_replication         = var.enable_replication
  access_log_bucket_name     = local.central_access_log_s
  ia_transition_days         = var.ia_transition_days
  glacier_transition_days    = var.glacier_transition_days
  quarantine_expiry_days     = var.quarantine_expiry_days
  failed_expiry_days         = var.failed_expiry_days
  exports_expiry_days        = var.exports_expiry_days
  noncurrent_version_days    = var.noncurrent_version_days

  depends_on = [terraform_data.landing_zone_contract]
}

module "metadata_store" {
  source = "./modules/metadata-store"

  table_names         = local.table_names
  kms_key_arn         = local.kms_arn["workload"]
  deletion_protection = var.enable_deletion_protection

  depends_on = [terraform_data.landing_zone_contract]
}

module "sqs" {
  source = "./modules/sqs"

  queue_names     = local.queue_names
  kms_key_arn     = local.kms_arn["workload"]
  intake_rule_arn = local.intake_rule_arn
}

module "notifications" {
  source = "./modules/notifications"

  topic_names = local.topic_names
  account_id  = local.account_id
  partition   = local.partition
  kms_key_arn = local.kms_arn["workload"]
  emails      = var.notification_emails
}

module "eventbridge" {
  source = "./modules/eventbridge"

  name_prefix        = local.name_prefix
  event_bus_name     = local.event_bus_name
  intake_bucket_name = local.bucket_names["intake"]
  ingest_queue_arn   = local.queue_arns["ingest"]
  events_dlq_arn     = local.queue_arns["events_dlq"]
  security_topic_arn = local.topic_arns["security"]
  alerts_topic_arn   = local.topic_arns["alerts"]
  events_topic_arn   = local.topic_arns["events"]
  state_machine_arn  = local.state_machine_arn
  enable_archive     = var.enable_event_archive

  depends_on = [module.sqs, module.notifications, module.document_storage]
}

# ---------------- IAM (one role per function) ----------------
module "iam" {
  source = "./modules/iam"

  name_prefix                        = local.name_prefix
  account_id                         = local.account_id
  partition                          = local.partition
  function_names                     = local.function_names
  function_arns                      = local.function_arns
  workflow_function_keys             = local.workflow_function_keys
  bucket_names                       = local.bucket_names
  table_arns                         = local.table_arns
  queue_arns                         = local.queue_arns
  topic_arns                         = local.topic_arns
  state_machine_arn                  = local.state_machine_arn
  event_bus_arn                      = local.event_bus_arn
  textract_staging_bucket_arn        = local.s3_arn["textract-staging"]
  textract_role_arn                  = "arn:${local.partition}:iam::${local.account_id}:role/${local.textract_role_name}"
  kms_arns                           = local.kms_all_arns
  comprehend_endpoint_arn            = var.enable_comprehend ? var.comprehend_endpoint_arn : ""
  bedrock_enabled                    = var.enable_bedrock
  bedrock_approved_models_policy_arn = local.bedrock_policy_arn
  opensearch_arn                     = var.enable_opensearch ? local.opensearch_arn : ""
  vpc_functions                      = local.vpc_functions
}

# ---------------- Pipeline stages ----------------
module "document_ingestion" {
  source = "./modules/document-ingestion"

  function_names         = local.function_names
  role_arns              = module.iam.lambda_role_arns
  zip_path               = local.zip_path
  zip_hash               = local.zip_hash
  environment            = local.lambda_environment
  log_retention_days     = var.log_retention_days
  kms_key_arn            = local.kms_arn["workload"]
  enable_xray            = var.enable_xray
  name_prefix            = local.name_prefix
  region                 = var.primary_region
  ingest_queue_arn       = local.queue_arns["ingest"]
  mfa_configuration      = var.cognito_mfa_configuration
  deletion_protection    = var.enable_deletion_protection
  throttle_rate_limit    = var.api_throttle_rate_limit
  throttle_burst_limit   = var.api_throttle_burst_limit
  ingest_max_concurrency = var.ingest_max_concurrency

  depends_on = [module.sqs]
}

module "file_validation" {
  source = "./modules/file-validation"

  function_names     = local.function_names
  role_arns          = module.iam.lambda_role_arns
  zip_path           = local.zip_path
  zip_hash           = local.zip_hash
  environment        = local.lambda_environment
  log_retention_days = var.log_retention_days
  kms_key_arn        = local.kms_arn["workload"]
  enable_xray        = var.enable_xray
}

module "malware_scanning" {
  source = "./modules/malware-scanning"

  function_names          = local.function_names
  role_arns               = module.iam.lambda_role_arns
  zip_path                = local.zip_path
  zip_hash                = local.zip_hash
  environment             = local.lambda_environment
  log_retention_days      = var.log_retention_days
  kms_key_arn             = local.kms_arn["workload"]
  enable_xray             = var.enable_xray
  name_prefix             = local.name_prefix
  account_id              = local.account_id
  partition               = local.partition
  enable_malware_scanning = var.enable_malware_scanning
  intake_bucket_name      = local.bucket_names["intake"]
  intake_bucket_arn       = local.s3_arn["intake"]
  documents_kms_key_arn   = local.kms_arn["documents"]

  depends_on = [module.document_storage]
}

module "textract" {
  source = "./modules/textract"
  providers = {
    aws          = aws
    aws.textract = aws.textract
  }

  function_names      = local.function_names
  role_arns           = module.iam.lambda_role_arns
  zip_path            = local.zip_path
  zip_hash            = local.zip_hash
  environment         = local.lambda_environment
  log_retention_days  = var.log_retention_days
  kms_key_arn         = local.kms_arn["workload"]
  enable_xray         = var.enable_xray
  account_id          = local.account_id
  staging_bucket_name = local.bucket_names["textract-staging"]
  topic_name          = local.textract_topic_name
  textract_role_name  = local.textract_role_name
  staging_kms_key_arn = local.kms_arn["documents"]

  depends_on = [terraform_data.landing_zone_contract]
}

module "classification" {
  source = "./modules/classification"

  function_names     = local.function_names
  role_arns          = module.iam.lambda_role_arns
  zip_path           = local.zip_path
  zip_hash           = local.zip_hash
  environment        = local.lambda_environment
  log_retention_days = var.log_retention_days
  kms_key_arn        = local.kms_arn["workload"]
  enable_xray        = var.enable_xray
  rules_version      = "1.0.0"
}

module "human_review" {
  source = "./modules/human-review"

  function_names     = local.function_names
  role_arns          = module.iam.lambda_role_arns
  zip_path           = local.zip_path
  zip_hash           = local.zip_hash
  environment        = local.lambda_environment
  log_retention_days = var.log_retention_days
  kms_key_arn        = local.kms_arn["workload"]
  enable_xray        = var.enable_xray
  name_prefix        = local.name_prefix
  review_queue_arn   = local.queue_arns["review"]
  api_id             = module.document_ingestion.api_id
  api_execution_arn  = module.document_ingestion.api_execution_arn
  authorizer_id      = module.document_ingestion.authorizer_id

  depends_on = [module.sqs]
}

module "workflow" {
  source = "./modules/workflow"

  function_names           = local.function_names
  role_arns                = module.iam.lambda_role_arns
  zip_path                 = local.zip_path
  zip_hash                 = local.zip_hash
  environment              = local.lambda_environment
  log_retention_days       = var.log_retention_days
  kms_key_arn              = local.kms_arn["workload"]
  enable_xray              = var.enable_xray
  function_arns            = local.function_arns
  state_machine_name       = local.state_machine_name
  sfn_role_arn             = module.iam.sfn_role_arn
  review_queue_url         = local.queue_urls["review"]
  max_review_age_hours     = var.max_review_age_hours
  textract_timeout_seconds = var.textract_timeout_seconds
  api_id                   = module.document_ingestion.api_id
  api_execution_arn        = module.document_ingestion.api_execution_arn
  authorizer_id            = module.document_ingestion.authorizer_id

  depends_on = [module.file_validation, module.malware_scanning, module.textract, module.classification, module.search]
}

module "search" {
  source = "./modules/search"

  function_names             = local.function_names
  role_arns                  = module.iam.lambda_role_arns
  zip_path                   = local.zip_path
  zip_hash                   = local.zip_hash
  environment                = local.lambda_environment
  log_retention_days         = var.log_retention_days
  kms_key_arn                = local.kms_arn["workload"]
  kms_key_arn_lambda         = local.kms_arn["workload"]
  enable_xray                = var.enable_xray
  name_prefix                = local.name_prefix
  account_id                 = local.account_id
  region                     = var.primary_region
  partition                  = local.partition
  enable_opensearch          = var.enable_opensearch
  endpoint_mode              = var.opensearch_endpoint_mode
  domain_name                = local.opensearch_domain
  instance_type              = var.opensearch_instance_type
  instance_count             = var.opensearch_instance_count
  volume_gb                  = var.opensearch_volume_gb
  vpc_id                     = local.primary_vpc_id
  subnet_ids                 = local.primary_private_subnet_ids
  search_role_arns           = { for k in ["index_document", "search_api"] : k => module.iam.lambda_role_arns[k] }
  athena_results_bucket_name = "${local.name_prefix}-athena-results-${local.account_id}"
  audit_bucket_name          = local.bucket_names["audit"]
  analytics_kms_key_arn      = local.kms_arn["analytics"]
  queries_dir                = "${path.root}/queries"
  force_destroy              = !var.enable_deletion_protection
  api_id                     = module.document_ingestion.api_id
  api_execution_arn          = module.document_ingestion.api_execution_arn
  authorizer_id              = module.document_ingestion.authorizer_id
}

# ---------------- Operations ----------------
module "monitoring" {
  source = "./modules/monitoring"

  name_prefix       = local.name_prefix
  region            = var.primary_region
  account_id        = local.account_id
  alerts_topic_arn  = local.topic_arns["alerts"]
  state_machine_arn = local.state_machine_arn
  api_id            = module.document_ingestion.api_id
  function_names    = local.function_names
  dlq_names = {
    ingest-dlq = local.queue_names["ingest_dlq"]
    review-dlq = local.queue_names["review_dlq"]
    events-dlq = local.queue_names["events_dlq"]
  }
  age_queue_names = {
    ingest = local.queue_names["ingest"]
    review = local.queue_names["review"]
  }
  opensearch_domain_name = var.enable_opensearch ? local.opensearch_domain : null
  monthly_budget_usd     = var.monthly_budget_usd
  budget_emails          = var.notification_emails

  depends_on = [module.workflow]
}

module "backup" {
  source = "./modules/backup"
  count  = var.enable_backup ? 1 : 0
  providers = {
    aws    = aws
    aws.dr = aws.dr
  }

  name_prefix              = local.name_prefix
  partition                = local.partition
  kms_key_arn              = local.kms_arn["backup"]
  kms_key_arn_dr           = local.kms_arn_dr["backup"]
  enable_cross_region_copy = var.enable_backup_cross_region_copy
  retention_days           = var.backup_retention_days
  resource_arns            = local.backup_resource_arns

  depends_on = [module.metadata_store, module.document_storage]
}

module "security" {
  source = "./modules/security"

  name_prefix = local.name_prefix
  environment = var.environment
  kms_key_arn = local.kms_arn["workload"]
}
