# ============================================================
# Module: document-storage
# ============================================================
# Workload document buckets (legal documents are WORKLOAD data, never
# stored in the Landing Zone's centralised logging buckets).
# intake -> validated -> processed ; quarantine / failed / legal-hold /
# exports / audit. Optional: Object Lock, cross-region replication,
# server-access logging to the Landing Zone bucket (same-region only).
# ============================================================

terraform {
  required_providers {
    aws = {
      source                = "hashicorp/aws"
      configuration_aliases = [aws.dr]
    }
  }
}

locals {
  keys = keys(var.bucket_names)

  lock_keys        = var.enable_object_lock ? ["legal-hold", "audit"] : []
  replicated_keys  = var.enable_replication ? ["validated", "processed", "legal-hold", "audit"] : []
  no_delete_keys   = ["audit", "legal-hold"]
  kms_arn          = var.kms_key_arn
  access_log_names = var.access_log_bucket_name == null ? [] : local.keys

  # lifecycle: ia/glacier transitions, expiry, noncurrent expiry
  lifecycle = {
    intake       = { ia = 0, glacier = 0, expire = 7, noncurrent = 7 }
    quarantine   = { ia = 0, glacier = 0, expire = var.quarantine_expiry_days, noncurrent = 30 }
    validated    = { ia = var.ia_transition_days, glacier = var.glacier_transition_days, expire = 0, noncurrent = var.noncurrent_version_days }
    processed    = { ia = var.ia_transition_days, glacier = var.glacier_transition_days, expire = 0, noncurrent = var.noncurrent_version_days }
    failed       = { ia = 0, glacier = 0, expire = var.failed_expiry_days, noncurrent = 30 }
    "legal-hold" = { ia = 0, glacier = 0, expire = 0, noncurrent = 0 } # never auto-expire
    exports      = { ia = 0, glacier = 0, expire = var.exports_expiry_days, noncurrent = 1 }
    audit        = { ia = var.ia_transition_days, glacier = var.glacier_transition_days, expire = 0, noncurrent = 0 }
  }
}

resource "aws_s3_bucket" "this" {
  for_each = var.bucket_names

  bucket              = each.value
  force_destroy       = var.force_destroy
  object_lock_enabled = contains(local.lock_keys, each.key)

  tags = { Name = each.value, DocumentStage = each.key }
}

resource "aws_s3_bucket_versioning" "this" {
  for_each = aws_s3_bucket.this
  bucket   = each.value.id

  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_bucket_server_side_encryption_configuration" "this" {
  for_each = aws_s3_bucket.this
  bucket   = each.value.id

  rule {
    bucket_key_enabled = true
    apply_server_side_encryption_by_default {
      sse_algorithm     = "aws:kms"
      kms_master_key_id = local.kms_arn # null => AWS-managed aws/s3 (dev/test)
    }
  }
}

resource "aws_s3_bucket_public_access_block" "this" {
  for_each                = aws_s3_bucket.this
  bucket                  = each.value.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_ownership_controls" "this" {
  for_each = aws_s3_bucket.this
  bucket   = each.value.id

  rule {
    object_ownership = "BucketOwnerEnforced"
  }
}

resource "aws_s3_bucket_policy" "this" {
  for_each = aws_s3_bucket.this
  bucket   = each.value.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = concat([
      {
        Sid       = "DenyInsecureTransport"
        Effect    = "Deny"
        Principal = "*"
        Action    = "s3:*"
        Resource  = [each.value.arn, "${each.value.arn}/*"]
        Condition = { Bool = { "aws:SecureTransport" = "false" } }
      }
      ], contains(local.no_delete_keys, each.key) ? [
      {
        Sid       = "DenyObjectDeletion"
        Effect    = "Deny"
        Principal = "*"
        Action    = ["s3:DeleteObject", "s3:DeleteObjectVersion"]
        Resource  = "${each.value.arn}/*"
      }
    ] : [])
  })

  depends_on = [aws_s3_bucket_public_access_block.this]
}

resource "aws_s3_bucket_lifecycle_configuration" "this" {
  for_each = aws_s3_bucket.this
  bucket   = each.value.id

  rule {
    id     = "stage-lifecycle"
    status = "Enabled"
    filter {}

    abort_incomplete_multipart_upload {
      days_after_initiation = 7
    }

    dynamic "transition" {
      for_each = local.lifecycle[each.key].ia > 0 ? [1] : []
      content {
        days          = local.lifecycle[each.key].ia
        storage_class = "STANDARD_IA"
      }
    }

    dynamic "transition" {
      for_each = local.lifecycle[each.key].glacier > 0 ? [1] : []
      content {
        days          = local.lifecycle[each.key].glacier
        storage_class = "GLACIER"
      }
    }

    dynamic "expiration" {
      for_each = local.lifecycle[each.key].expire > 0 ? [1] : []
      content {
        days = local.lifecycle[each.key].expire
      }
    }

    dynamic "noncurrent_version_expiration" {
      for_each = local.lifecycle[each.key].noncurrent > 0 ? [1] : []
      content {
        noncurrent_days = local.lifecycle[each.key].noncurrent
      }
    }
  }

  depends_on = [aws_s3_bucket_versioning.this]
}

resource "aws_s3_bucket_object_lock_configuration" "this" {
  for_each = toset(local.lock_keys)
  bucket   = aws_s3_bucket.this[each.key].id

  rule {
    default_retention {
      mode = var.object_lock_mode
      days = var.object_lock_retention_days
    }
  }

  depends_on = [aws_s3_bucket_versioning.this]
}

# Intake events -> EventBridge (buffered by SQS downstream)
resource "aws_s3_bucket_notification" "intake" {
  bucket      = aws_s3_bucket.this["intake"].id
  eventbridge = true
}

resource "aws_s3_bucket_logging" "this" {
  for_each = toset(local.access_log_names)
  bucket   = aws_s3_bucket.this[each.key].id

  target_bucket = var.access_log_bucket_name
  target_prefix = "document-processing/access-logs/${each.key}/"
}

# ---------------- Optional cross-region replication ----------------
resource "aws_s3_bucket" "dr" {
  for_each = toset(local.replicated_keys)
  provider = aws.dr

  bucket              = "${var.bucket_names[each.key]}-dr"
  force_destroy       = var.force_destroy
  object_lock_enabled = contains(local.lock_keys, each.key)

  tags = { Name = "${var.bucket_names[each.key]}-dr", DocumentStage = each.key, Role = "dr-replica" }
}

resource "aws_s3_bucket_versioning" "dr" {
  for_each = aws_s3_bucket.dr
  provider = aws.dr
  bucket   = each.value.id

  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_bucket_server_side_encryption_configuration" "dr" {
  for_each = aws_s3_bucket.dr
  provider = aws.dr
  bucket   = each.value.id

  rule {
    bucket_key_enabled = true
    apply_server_side_encryption_by_default {
      sse_algorithm     = "aws:kms"
      kms_master_key_id = var.kms_key_arn_dr
    }
  }
}

resource "aws_s3_bucket_public_access_block" "dr" {
  for_each                = aws_s3_bucket.dr
  provider                = aws.dr
  bucket                  = each.value.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_ownership_controls" "dr" {
  for_each = aws_s3_bucket.dr
  provider = aws.dr
  bucket   = each.value.id

  rule {
    object_ownership = "BucketOwnerEnforced"
  }
}

resource "aws_s3_bucket_policy" "dr" {
  for_each = aws_s3_bucket.dr
  provider = aws.dr
  bucket   = each.value.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Sid       = "DenyInsecureTransport"
      Effect    = "Deny"
      Principal = "*"
      Action    = "s3:*"
      Resource  = [each.value.arn, "${each.value.arn}/*"]
      Condition = { Bool = { "aws:SecureTransport" = "false" } }
    }]
  })

  depends_on = [aws_s3_bucket_public_access_block.dr]
}

resource "aws_iam_role" "replication" {
  count = var.enable_replication ? 1 : 0
  name  = "${var.name_prefix}-s3-replication"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "s3.amazonaws.com" }
      Action    = "sts:AssumeRole"
    }]
  })
}

resource "aws_iam_role_policy" "replication" {
  count = var.enable_replication ? 1 : 0
  name  = "replication"
  role  = aws_iam_role.replication[0].id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect   = "Allow"
        Action   = ["s3:GetReplicationConfiguration", "s3:ListBucket"]
        Resource = [for k in local.replicated_keys : aws_s3_bucket.this[k].arn]
      },
      {
        Effect   = "Allow"
        Action   = ["s3:GetObjectVersionForReplication", "s3:GetObjectVersionAcl", "s3:GetObjectVersionTagging"]
        Resource = [for k in local.replicated_keys : "${aws_s3_bucket.this[k].arn}/*"]
      },
      {
        Effect   = "Allow"
        Action   = ["s3:ReplicateObject", "s3:ReplicateDelete", "s3:ReplicateTags"]
        Resource = [for k in local.replicated_keys : "${aws_s3_bucket.dr[k].arn}/*"]
      },
      {
        Effect   = "Allow"
        Action   = ["kms:Decrypt"]
        Resource = compact([var.kms_key_arn])
      },
      {
        Effect   = "Allow"
        Action   = ["kms:Encrypt", "kms:GenerateDataKey"]
        Resource = compact([var.kms_key_arn_dr])
      }
    ]
  })
}

resource "aws_s3_bucket_replication_configuration" "this" {
  for_each = toset(local.replicated_keys)
  bucket   = aws_s3_bucket.this[each.key].id
  role     = aws_iam_role.replication[0].arn

  rule {
    id     = "dr-replication"
    status = "Enabled"
    filter {}

    delete_marker_replication {
      status = "Disabled" # deletions are never propagated to the DR copy
    }

    source_selection_criteria {
      sse_kms_encrypted_objects {
        status = "Enabled"
      }
    }

    destination {
      bucket        = aws_s3_bucket.dr[each.key].arn
      storage_class = "STANDARD_IA"

      encryption_configuration {
        replica_kms_key_id = var.kms_key_arn_dr
      }

      replication_time {
        status = "Enabled"
        time {
          minutes = 15
        }
      }

      metrics {
        status = "Enabled"
        event_threshold {
          minutes = 15
        }
      }
    }
  }

  depends_on = [aws_s3_bucket_versioning.this, aws_s3_bucket_versioning.dr]
}
