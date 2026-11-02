# ============================================================
# Module: classification
# classify_document : versioned deterministic rules first; optional
#                     Comprehend custom classification and Bedrock enrichment
#                     (both disabled unless enabled and approved)
# validate_metadata : required-field, case-association and risk checks that
#                     decide whether human review is needed
# Classification output is advisory — it is not legal advice.
# ============================================================

locals {
  functions = {
    classify_document = {
      description = "Classifies documents (rules v${var.rules_version}; optional Comprehend/Bedrock)."
      handler     = "classification.classify_document"
      memory      = 512
      timeout     = 120
      env         = { CLASSIFICATION_RULES_VERSION = var.rules_version }
    }
    validate_metadata = {
      description = "Validates metadata and decides whether review is required."
      handler     = "classification.validate_metadata"
      memory      = 256
      timeout     = 30
    }
  }
}

module "fn" {
  source   = "../lambda-function"
  for_each = local.functions

  function_name      = var.function_names[each.key]
  description        = each.value.description
  handler            = each.value.handler
  role_arn           = var.role_arns[each.key]
  zip_path           = var.zip_path
  zip_hash           = var.zip_hash
  memory_size        = each.value.memory
  timeout            = each.value.timeout
  environment        = merge(var.environment, try(each.value.env, {}))
  log_retention_days = var.log_retention_days
  kms_key_arn        = var.kms_key_arn
  enable_xray        = var.enable_xray
}
