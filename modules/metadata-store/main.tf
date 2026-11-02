# ============================================================
# Module: metadata-store — DynamoDB (on-demand, PITR)
# ============================================================
# documents    : metadata + workflow status (key access patterns via GSIs)
# idempotency  : client idempotency keys (TTL)
# cases        : case registry + authorisation (matter-level access)
# review_tasks : human-review queue (holds Step Functions task tokens)
# Encryption: AWS-owned key by default (dev/test); Landing Zone CMK (prod).
# ============================================================

locals {
  sse_cmk = var.kms_key_arn != null
}

resource "aws_dynamodb_table" "documents" {
  name                        = var.table_names["documents"]
  billing_mode                = "PAY_PER_REQUEST"
  hash_key                    = "document_id"
  deletion_protection_enabled = var.deletion_protection

  attribute {
    name = "document_id"
    type = "S"
  }
  attribute {
    name = "case_id"
    type = "S"
  }
  attribute {
    name = "client_id"
    type = "S"
  }
  attribute {
    name = "tenant_checksum"
    type = "S"
  }
  attribute {
    name = "processing_status"
    type = "S"
  }
  attribute {
    name = "upload_timestamp"
    type = "S"
  }
  attribute {
    name = "textract_job_id"
    type = "S"
  }

  global_secondary_index {
    name            = "case_index"
    hash_key        = "case_id"
    range_key       = "upload_timestamp"
    projection_type = "ALL"
  }
  global_secondary_index {
    name            = "client_index"
    hash_key        = "client_id"
    range_key       = "upload_timestamp"
    projection_type = "ALL"
  }
  global_secondary_index {
    name            = "checksum_index"
    hash_key        = "tenant_checksum"
    projection_type = "ALL"
  }
  global_secondary_index {
    name            = "status_index"
    hash_key        = "processing_status"
    range_key       = "upload_timestamp"
    projection_type = "ALL"
  }
  global_secondary_index {
    name            = "textract_job_index"
    hash_key        = "textract_job_id"
    projection_type = "KEYS_ONLY"
  }

  point_in_time_recovery {
    enabled = true
  }

  dynamic "server_side_encryption" {
    for_each = local.sse_cmk ? [1] : []
    content {
      enabled     = true
      kms_key_arn = var.kms_key_arn
    }
  }

  tags = { Name = var.table_names["documents"] }
}

resource "aws_dynamodb_table" "idempotency" {
  name                        = var.table_names["idempotency"]
  billing_mode                = "PAY_PER_REQUEST"
  hash_key                    = "idempotency_key"
  deletion_protection_enabled = var.deletion_protection

  attribute {
    name = "idempotency_key"
    type = "S"
  }

  ttl {
    attribute_name = "expires_at"
    enabled        = true
  }

  point_in_time_recovery {
    enabled = true
  }

  dynamic "server_side_encryption" {
    for_each = local.sse_cmk ? [1] : []
    content {
      enabled     = true
      kms_key_arn = var.kms_key_arn
    }
  }

  tags = { Name = var.table_names["idempotency"] }
}

resource "aws_dynamodb_table" "cases" {
  name                        = var.table_names["cases"]
  billing_mode                = "PAY_PER_REQUEST"
  hash_key                    = "case_id"
  deletion_protection_enabled = var.deletion_protection

  attribute {
    name = "case_id"
    type = "S"
  }
  attribute {
    name = "tenant_id"
    type = "S"
  }

  global_secondary_index {
    name            = "tenant_index"
    hash_key        = "tenant_id"
    projection_type = "ALL"
  }

  point_in_time_recovery {
    enabled = true
  }

  dynamic "server_side_encryption" {
    for_each = local.sse_cmk ? [1] : []
    content {
      enabled     = true
      kms_key_arn = var.kms_key_arn
    }
  }

  tags = { Name = var.table_names["cases"] }
}

resource "aws_dynamodb_table" "review_tasks" {
  name                        = var.table_names["review_tasks"]
  billing_mode                = "PAY_PER_REQUEST"
  hash_key                    = "review_id"
  deletion_protection_enabled = var.deletion_protection

  attribute {
    name = "review_id"
    type = "S"
  }
  attribute {
    name = "review_status"
    type = "S"
  }
  attribute {
    name = "due_at"
    type = "S"
  }

  global_secondary_index {
    name            = "status_index"
    hash_key        = "review_status"
    range_key       = "due_at"
    projection_type = "ALL"
  }

  point_in_time_recovery {
    enabled = true
  }

  dynamic "server_side_encryption" {
    for_each = local.sse_cmk ? [1] : []
    content {
      enabled     = true
      kms_key_arn = var.kms_key_arn
    }
  }

  tags = { Name = var.table_names["review_tasks"] }
}
