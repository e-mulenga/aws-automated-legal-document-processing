# ============================================================
# Module: iam — one least-privilege execution role per Lambda function
# plus the Step Functions role. Resources are scoped to this workload's
# buckets/tables/queues/topics by deterministic name; where an AWS API has
# no resource-level permission (Textract, Step Functions callbacks) the
# action is limited and documented in docs/threat-model.md.
# ============================================================

locals {
  p = var.partition

  b = { for k, v in var.bucket_names : k => "arn:${local.p}:s3:::${v}" }
  t = var.table_arns
  q = var.queue_arns

  doc_indexes = ["${local.t["documents"]}/index/*"]

  kms_stmt = length(var.kms_arns) == 0 ? [] : [{
    actions   = ["kms:Decrypt", "kms:Encrypt", "kms:GenerateDataKey", "kms:DescribeKey"]
    resources = var.kms_arns
  }]

  audit_put = [{ actions = ["s3:PutObject"], resources = ["${local.b["audit"]}/audit/*"] }]

  # function => list of { actions, resources }
  policies = {
    upload_api = [
      { actions = ["s3:PutObject"], resources = ["${local.b["intake"]}/*"] },
      { actions = ["dynamodb:PutItem", "dynamodb:GetItem"], resources = [local.t["documents"], local.t["idempotency"]] },
      { actions = ["dynamodb:GetItem"], resources = [local.t["cases"]] },
    ]
    download_api = [
      { actions = ["s3:GetObject"], resources = ["${local.b["validated"]}/*", "${local.b["processed"]}/*", "${local.b["legal-hold"]}/*", "${local.b["exports"]}/*"] },
      { actions = ["dynamodb:GetItem"], resources = [local.t["documents"], local.t["cases"]] },
    ]
    ingest_trigger = [
      { actions = ["states:StartExecution"], resources = [var.state_machine_arn] },
      { actions = ["sqs:ReceiveMessage", "sqs:DeleteMessage", "sqs:GetQueueAttributes", "sqs:ChangeMessageVisibility"], resources = [local.q["ingest"]] },
      { actions = ["dynamodb:UpdateItem"], resources = [local.t["documents"]] },
    ]
    validate_upload = [
      { actions = ["s3:GetObject", "s3:GetObjectVersion"], resources = ["${local.b["intake"]}/*"] },
      { actions = ["dynamodb:UpdateItem", "dynamodb:GetItem"], resources = [local.t["documents"]] },
    ]
    check_scan_status = [
      { actions = ["s3:GetObjectTagging", "s3:GetObjectVersionTagging"], resources = ["${local.b["intake"]}/*"] },
    ]
    quarantine_document = [
      { actions = ["s3:GetObject", "s3:GetObjectVersion", "s3:DeleteObject", "s3:DeleteObjectVersion"], resources = ["${local.b["intake"]}/*"] },
      { actions = ["s3:PutObject"], resources = ["${local.b["quarantine"]}/*"] },
      { actions = ["dynamodb:UpdateItem"], resources = [local.t["documents"]] },
      { actions = ["sns:Publish"], resources = [var.topic_arns["security"]] },
    ]
    register_document = [
      { actions = ["s3:GetObject", "s3:GetObjectVersion", "s3:DeleteObject", "s3:DeleteObjectVersion"], resources = ["${local.b["intake"]}/*"] },
      { actions = ["s3:PutObject"], resources = ["${local.b["validated"]}/*"] },
      { actions = ["dynamodb:UpdateItem", "dynamodb:GetItem"], resources = [local.t["documents"]] },
      { actions = ["dynamodb:Query"], resources = local.doc_indexes },
      { actions = ["sns:Publish"], resources = [var.topic_arns["events"]] },
    ]
    textract_start = [
      { actions = ["s3:GetObject"], resources = ["${local.b["validated"]}/*"] },
      { actions = ["s3:PutObject"], resources = ["${var.textract_staging_bucket_arn}/*"] },
      { actions = ["dynamodb:UpdateItem"], resources = [local.t["documents"]] },
      { actions = ["textract:StartDocumentAnalysis"], resources = ["*"] }, # no resource-level permissions
      { actions = ["iam:PassRole"], resources = [var.textract_role_arn] },
    ]
    textract_complete = [
      { actions = ["dynamodb:Query"], resources = local.doc_indexes },
      { actions = ["dynamodb:GetItem", "dynamodb:UpdateItem"], resources = [local.t["documents"]] },
      { actions = ["states:SendTaskSuccess", "states:SendTaskFailure"], resources = ["*"] }, # token-authorised; no resource-level permission
    ]
    extraction_postprocess = [
      { actions = ["s3:GetObject", "s3:DeleteObject"], resources = ["${var.textract_staging_bucket_arn}/*"] },
      { actions = ["s3:ListBucket"], resources = [var.textract_staging_bucket_arn] },
      { actions = ["s3:PutObject"], resources = ["${local.b["processed"]}/*"] },
      { actions = ["dynamodb:UpdateItem", "dynamodb:GetItem"], resources = [local.t["documents"]] },
    ]
    classify_document = concat([
      { actions = ["s3:GetObject", "s3:PutObject"], resources = ["${local.b["processed"]}/*"] },
      { actions = ["dynamodb:UpdateItem", "dynamodb:GetItem"], resources = [local.t["documents"]] },
      ], var.comprehend_endpoint_arn == "" ? [] : [
      { actions = ["comprehend:ClassifyDocument"], resources = [var.comprehend_endpoint_arn] },
      ], var.bedrock_enabled ? [
      { actions = ["bedrock:InvokeModel", "bedrock:Converse", "bedrock:ApplyGuardrail"], resources = ["*"] },
    ] : [])
    validate_metadata = [
      { actions = ["dynamodb:GetItem", "dynamodb:UpdateItem"], resources = [local.t["documents"]] },
      { actions = ["dynamodb:GetItem"], resources = [local.t["cases"]] },
    ]
    associate_case = [
      { actions = ["dynamodb:GetItem", "dynamodb:UpdateItem"], resources = [local.t["documents"]] },
      { actions = ["dynamodb:GetItem"], resources = [local.t["cases"]] },
    ]
    index_document = concat([
      { actions = ["s3:GetObject"], resources = ["${local.b["processed"]}/*"] },
      { actions = ["dynamodb:GetItem", "dynamodb:UpdateItem"], resources = [local.t["documents"]] },
      ], var.opensearch_arn == "" ? [] : [
      { actions = ["es:ESHttpPut", "es:ESHttpPost", "es:ESHttpHead", "es:ESHttpGet"], resources = ["${var.opensearch_arn}/*"] },
    ])
    finalize_document = [
      { actions = ["s3:GetObject", "s3:GetObjectVersion"], resources = ["${local.b["validated"]}/*", "${local.b["processed"]}/*"] },
      { actions = ["s3:PutObject", "s3:PutObjectLegalHold"], resources = ["${local.b["legal-hold"]}/*"] },
      { actions = ["dynamodb:GetItem", "dynamodb:UpdateItem"], resources = [local.t["documents"]] },
      { actions = ["events:PutEvents"], resources = [var.event_bus_arn] },
      { actions = ["sns:Publish"], resources = [var.topic_arns["events"]] },
    ]
    handle_failure = [
      { actions = ["s3:GetObject", "s3:GetObjectVersion", "s3:DeleteObject", "s3:DeleteObjectVersion"], resources = ["${local.b["intake"]}/*"] },
      { actions = ["s3:GetObject"], resources = ["${local.b["validated"]}/*"] },
      { actions = ["s3:PutObject"], resources = ["${local.b["failed"]}/*"] },
      { actions = ["dynamodb:GetItem", "dynamodb:UpdateItem"], resources = [local.t["documents"]] },
      { actions = ["sns:Publish"], resources = [var.topic_arns["alerts"]] },
    ]
    review_intake = [
      { actions = ["sqs:ReceiveMessage", "sqs:DeleteMessage", "sqs:GetQueueAttributes", "sqs:ChangeMessageVisibility"], resources = [local.q["review"]] },
      { actions = ["dynamodb:PutItem"], resources = [local.t["review_tasks"]] },
      { actions = ["dynamodb:GetItem", "dynamodb:UpdateItem"], resources = [local.t["documents"]] },
      { actions = ["sns:Publish"], resources = [var.topic_arns["events"]] },
    ]
    review_api = [
      { actions = ["dynamodb:GetItem", "dynamodb:UpdateItem", "dynamodb:Query"], resources = [local.t["review_tasks"], "${local.t["review_tasks"]}/index/*"] },
      { actions = ["dynamodb:GetItem", "dynamodb:UpdateItem"], resources = [local.t["documents"]] },
      { actions = ["dynamodb:GetItem"], resources = [local.t["cases"]] },
      { actions = ["states:SendTaskSuccess", "states:SendTaskFailure"], resources = ["*"] },
    ]
    review_escalation = [
      { actions = ["dynamodb:Query", "dynamodb:UpdateItem"], resources = [local.t["review_tasks"], "${local.t["review_tasks"]}/index/*"] },
      { actions = ["sns:Publish"], resources = [var.topic_arns["alerts"]] },
    ]
    search_api = concat([
      { actions = ["dynamodb:GetItem", "dynamodb:Query"], resources = [local.t["documents"], "${local.t["documents"]}/index/*", local.t["cases"], "${local.t["cases"]}/index/*"] },
      ], var.opensearch_arn == "" ? [] : [
      { actions = ["es:ESHttpPost", "es:ESHttpGet"], resources = ["${var.opensearch_arn}/*"] },
    ])
    legal_hold = [
      { actions = ["dynamodb:GetItem", "dynamodb:UpdateItem"], resources = [local.t["documents"]] },
      { actions = ["dynamodb:GetItem"], resources = [local.t["cases"]] },
      { actions = ["s3:GetObject", "s3:GetObjectVersion"], resources = ["${local.b["validated"]}/*"] },
      { actions = ["s3:PutObject", "s3:PutObjectLegalHold"], resources = ["${local.b["legal-hold"]}/*"] },
      { actions = ["events:PutEvents"], resources = [var.event_bus_arn] },
    ]
  }

  # Functions that write audit evidence (all except pure helpers)
  audit_exempt = ["check_scan_status", "textract_complete", "index_document", "review_escalation", "ingest_trigger"]
}

data "aws_iam_policy_document" "assume_lambda" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "Service"
      identifiers = ["lambda.amazonaws.com"]
    }
    condition {
      test     = "StringEquals"
      variable = "aws:SourceAccount"
      values   = [var.account_id]
    }
  }
}

resource "aws_iam_role" "lambda" {
  for_each = var.function_names

  name               = "${each.value}-role"
  assume_role_policy = data.aws_iam_policy_document.assume_lambda.json
}

data "aws_iam_policy_document" "lambda" {
  for_each = var.function_names

  statement {
    sid       = "Logs"
    actions   = ["logs:CreateLogStream", "logs:PutLogEvents"]
    resources = ["arn:${local.p}:logs:*:${var.account_id}:log-group:/aws/lambda/${each.value}:*"]
  }

  statement {
    sid       = "Tracing"
    actions   = ["xray:PutTraceSegments", "xray:PutTelemetryRecords"]
    resources = ["*"]
  }

  dynamic "statement" {
    for_each = concat(
      local.policies[each.key],
      contains(local.audit_exempt, each.key) ? [] : local.audit_put,
      local.kms_stmt
    )
    content {
      actions   = statement.value.actions
      resources = statement.value.resources
    }
  }
}

resource "aws_iam_role_policy" "lambda" {
  for_each = var.function_names
  name     = "least-privilege"
  role     = aws_iam_role.lambda[each.key].id
  policy   = data.aws_iam_policy_document.lambda[each.key].json
}

resource "aws_iam_role_policy_attachment" "vpc_access" {
  for_each   = var.vpc_functions
  role       = aws_iam_role.lambda[each.key].name
  policy_arn = "arn:${local.p}:iam::aws:policy/service-role/AWSLambdaVPCAccessExecutionRole"
}

# Landing Zone approved-models policy for Bedrock (optional)
resource "aws_iam_role_policy_attachment" "bedrock_approved" {
  count      = var.bedrock_enabled && var.bedrock_approved_models_policy_arn != "" ? 1 : 0
  role       = aws_iam_role.lambda["classify_document"].name
  policy_arn = var.bedrock_approved_models_policy_arn
}

# ---------------- Step Functions role ----------------
data "aws_iam_policy_document" "assume_sfn" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "Service"
      identifiers = ["states.amazonaws.com"]
    }
    condition {
      test     = "StringEquals"
      variable = "aws:SourceAccount"
      values   = [var.account_id]
    }
  }
}

resource "aws_iam_role" "sfn" {
  name               = "${var.name_prefix}-workflow-role"
  assume_role_policy = data.aws_iam_policy_document.assume_sfn.json
}

data "aws_iam_policy_document" "sfn" {
  statement {
    sid       = "InvokeWorkflowFunctions"
    actions   = ["lambda:InvokeFunction"]
    resources = [for k in var.workflow_function_keys : var.function_arns[k]]
  }
  statement {
    sid       = "ReviewQueue"
    actions   = ["sqs:SendMessage"]
    resources = [local.q["review"]]
  }
  statement {
    sid       = "ExecutionLogs"
    actions   = ["logs:CreateLogDelivery", "logs:GetLogDelivery", "logs:UpdateLogDelivery", "logs:DeleteLogDelivery", "logs:ListLogDeliveries", "logs:PutResourcePolicy", "logs:DescribeResourcePolicies", "logs:DescribeLogGroups"]
    resources = ["*"] # log delivery APIs have no resource-level permissions
  }
  statement {
    sid       = "Tracing"
    actions   = ["xray:PutTraceSegments", "xray:PutTelemetryRecords", "xray:GetSamplingRules", "xray:GetSamplingTargets"]
    resources = ["*"]
  }
  dynamic "statement" {
    for_each = length(var.kms_arns) == 0 ? [] : [1]
    content {
      sid       = "Kms"
      actions   = ["kms:Decrypt", "kms:GenerateDataKey"]
      resources = var.kms_arns
    }
  }
}

resource "aws_iam_role_policy" "sfn" {
  name   = "workflow"
  role   = aws_iam_role.sfn.id
  policy = data.aws_iam_policy_document.sfn.json
}
