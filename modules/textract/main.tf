# ============================================================
# Module: textract
# Asynchronous Textract (forms, tables, signatures) with a callback:
#   textract_start         (primary region)  copies the validated object to a
#                          transient staging bucket in the Textract region,
#                          starts the job, stores the Step Functions task token
#   Textract               writes JSON results to the staging bucket and
#                          publishes completion to an SNS topic
#   textract_complete      (Textract region) SNS -> SendTaskSuccess/Failure
#   extraction_postprocess (primary region)  pulls results into the processed
#                          bucket, computes confidence, deletes staging objects
# Textract requires the S3 object in the same region as the API call, hence
# the staging bucket. If textract_region == primary the same design applies
# without cross-border transfer. Document pages never go to logs.
# ============================================================

terraform {
  required_providers {
    aws = {
      source                = "hashicorp/aws"
      configuration_aliases = [aws.textract]
    }
  }
}

locals {
  primary_functions = {
    textract_start = {
      description = "Stages the document and starts an asynchronous Textract job."
      handler     = "extraction.textract_start"
      memory      = 1024
      timeout     = 300
    }
    extraction_postprocess = {
      description = "Collects Textract results, computes confidence, cleans staging."
      handler     = "extraction.extraction_postprocess"
      memory      = 1536
      timeout     = 900
    }
  }
}

# ---- Transient staging bucket (Textract region) ----------------
resource "aws_s3_bucket" "staging" {
  provider      = aws.textract
  bucket        = var.staging_bucket_name
  force_destroy = true # transient copies only; authoritative copy stays in the validated bucket

  tags = { Name = var.staging_bucket_name, DocumentStage = "textract-staging" }
}

resource "aws_s3_bucket_server_side_encryption_configuration" "staging" {
  provider = aws.textract
  bucket   = aws_s3_bucket.staging.id

  rule {
    bucket_key_enabled = true
    apply_server_side_encryption_by_default {
      sse_algorithm     = "aws:kms"
      kms_master_key_id = var.staging_kms_key_arn
    }
  }
}

resource "aws_s3_bucket_public_access_block" "staging" {
  provider                = aws.textract
  bucket                  = aws_s3_bucket.staging.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_ownership_controls" "staging" {
  provider = aws.textract
  bucket   = aws_s3_bucket.staging.id

  rule {
    object_ownership = "BucketOwnerEnforced"
  }
}

resource "aws_s3_bucket_policy" "staging" {
  provider = aws.textract
  bucket   = aws_s3_bucket.staging.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Sid       = "DenyInsecureTransport"
      Effect    = "Deny"
      Principal = "*"
      Action    = "s3:*"
      Resource  = [aws_s3_bucket.staging.arn, "${aws_s3_bucket.staging.arn}/*"]
      Condition = { Bool = { "aws:SecureTransport" = "false" } }
    }]
  })

  depends_on = [aws_s3_bucket_public_access_block.staging]
}

resource "aws_s3_bucket_lifecycle_configuration" "staging" {
  provider = aws.textract
  bucket   = aws_s3_bucket.staging.id

  rule {
    id     = "expire-transient-copies"
    status = "Enabled"
    filter {}

    expiration {
      days = 1 # safety net; postprocess deletes objects immediately after use
    }
    abort_incomplete_multipart_upload {
      days_after_initiation = 1
    }
  }
}

# ---- Completion topic + Textract publish role -------------------
resource "aws_sns_topic" "completion" {
  provider          = aws.textract
  name              = var.topic_name # must start with "AmazonTextract"
  kms_master_key_id = var.staging_kms_key_arn
}

data "aws_iam_policy_document" "assume_textract" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "Service"
      identifiers = ["textract.amazonaws.com"]
    }
    condition {
      test     = "StringEquals"
      variable = "aws:SourceAccount"
      values   = [var.account_id]
    }
  }
}

resource "aws_iam_role" "textract_publish" {
  name               = var.textract_role_name
  assume_role_policy = data.aws_iam_policy_document.assume_textract.json
}

resource "aws_iam_role_policy" "textract_publish" {
  name = "publish-completion"
  role = aws_iam_role.textract_publish.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = concat([
      { Effect = "Allow", Action = "sns:Publish", Resource = aws_sns_topic.completion.arn },
      { Effect = "Allow", Action = ["s3:GetObject"], Resource = "${aws_s3_bucket.staging.arn}/*" },
      { Effect = "Allow", Action = ["s3:PutObject"], Resource = "${aws_s3_bucket.staging.arn}/results/*" },
      ], var.staging_kms_key_arn == null ? [] : [
      { Effect = "Allow", Action = ["kms:Decrypt", "kms:GenerateDataKey"], Resource = var.staging_kms_key_arn }
    ])
  })
}

# ---- Functions ---------------------------------------------------
module "fn" {
  source   = "../lambda-function"
  for_each = local.primary_functions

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

module "fn_complete" {
  source    = "../lambda-function"
  providers = { aws = aws.textract }

  function_name      = var.function_names["textract_complete"]
  description        = "Receives Textract completion and resumes the workflow (callback)."
  handler            = "extraction.textract_complete"
  role_arn           = var.role_arns["textract_complete"]
  zip_path           = var.zip_path
  zip_hash           = var.zip_hash
  memory_size        = 256
  timeout            = 60
  environment        = var.environment
  log_retention_days = var.log_retention_days
  kms_key_arn        = var.staging_kms_key_arn
  enable_xray        = var.enable_xray
}

resource "aws_lambda_permission" "sns" {
  provider      = aws.textract
  statement_id  = "AllowTextractTopic"
  action        = "lambda:InvokeFunction"
  function_name = module.fn_complete.name
  principal     = "sns.amazonaws.com"
  source_arn    = aws_sns_topic.completion.arn
}

resource "aws_sns_topic_subscription" "complete" {
  provider  = aws.textract
  topic_arn = aws_sns_topic.completion.arn
  protocol  = "lambda"
  endpoint  = module.fn_complete.arn

  depends_on = [aws_lambda_permission.sns]
}
