# ============================================================
# Module: file-validation
# validate_upload  : size, extension, MIME/magic bytes, archive and
#                    password-protected PDF rejection, SHA-256 verification
# check_scan_status: reads the GuardDuty malware-scan tag on the intake object
# No unvalidated upload may enter the primary workflow.
# ============================================================

locals {
  functions = {
    validate_upload = {
      description = "Validates intake objects (type, size, checksum, protection)."
      handler     = "validation.validate_upload"
      memory      = 1024
      timeout     = 300
    }
    check_scan_status = {
      description = "Reads the malware scan status tag for an intake object."
      handler     = "validation.check_scan_status"
      memory      = 128
      timeout     = 15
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
