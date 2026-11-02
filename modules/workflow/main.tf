# ============================================================
# Module: workflow — Step Functions (Standard) orchestration
# ============================================================
# Idempotent (deterministic execution names set by ingest_trigger),
# retryable (exponential backoff), observable (logs, X-Ray, EventBridge
# failure alerts) and auditable (execution history + audit events).
# Task tokens (waitForTaskToken) are used for Textract completion and
# human review. State carries identifiers only — never document text.
# ============================================================

locals {
  functions = {
    register_document = {
      description = "Duplicate detection, idempotent registration, move to validated bucket."
      handler     = "registry.register_document"
      memory      = 1024
      timeout     = 120
    }
    associate_case = {
      description = "Validates and records case association."
      handler     = "registry.associate_case"
      memory      = 256
      timeout     = 30
    }
    finalize_document = {
      description = "Finalises status, legal-hold copies, events and notifications."
      handler     = "registry.finalize_document"
      memory      = 512
      timeout     = 120
    }
    handle_failure = {
      description = "Records failure category, moves artefacts to failed bucket, alerts."
      handler     = "registry.handle_failure"
      memory      = 512
      timeout     = 120
    }
    legal_hold = {
      description = "Places or releases a legal hold on a document (records managers)."
      handler     = "registry.legal_hold"
      memory      = 256
      timeout     = 30
    }
  }

  fn = var.function_arns

  retry_lambda = [{
    ErrorEquals     = ["Lambda.ServiceException", "Lambda.AWSLambdaException", "Lambda.SdkClientException", "Lambda.TooManyRequestsException"]
    IntervalSeconds = 2
    MaxAttempts     = 5
    BackoffRate     = 2
    JitterStrategy  = "FULL"
  }]

  to_failure = [{
    ErrorEquals = ["States.ALL"]
    ResultPath  = "$.error"
    Next        = "HandleFailure"
  }]

  invoke = "arn:aws:states:::lambda:invoke"

  states = {
    ValidateFile = {
      Type           = "Task"
      Resource       = local.invoke
      Parameters     = { FunctionName = local.fn["validate_upload"], "Payload.$" = "$" }
      ResultSelector = { "out.$" = "$.Payload" }
      ResultPath     = "$.validation"
      Retry          = local.retry_lambda
      Catch = [
        { ErrorEquals = ["ValidationRejected"], ResultPath = "$.error", Next = "SetUnsupported" },
        { ErrorEquals = ["States.ALL"], ResultPath = "$.error", Next = "HandleFailure" }
      ]
      Next = "WaitForScan"
    }
    SetUnsupported = { Type = "Pass", Result = "UNSUPPORTED", ResultPath = "$.quarantine_reason", Next = "Quarantine" }

    WaitForScan = { Type = "Wait", Seconds = 10, Next = "CheckScan" }
    CheckScan = {
      Type           = "Task"
      Resource       = local.invoke
      Parameters     = { FunctionName = local.fn["check_scan_status"], "Payload.$" = "$" }
      ResultSelector = { "out.$" = "$.Payload" }
      ResultPath     = "$.scan"
      Retry          = local.retry_lambda
      Catch          = local.to_failure
      Next           = "ScanChoice"
    }
    ScanChoice = {
      Type = "Choice"
      Choices = [
        { Variable = "$.scan.out.status", StringEquals = "NO_THREATS_FOUND", Next = "RegisterDocument" },
        { Variable = "$.scan.out.status", StringEquals = "THREATS_FOUND", Next = "SetMalware" },
        { Variable = "$.scan.out.status", StringEquals = "IN_PROGRESS", Next = "WaitForScan" }
      ]
      Default = "SetUnscanned" # UNSUPPORTED, FAILED, ACCESS_DENIED, TIMEOUT: treated as unsafe
    }
    SetMalware   = { Type = "Pass", Result = "MALWARE", ResultPath = "$.quarantine_reason", Next = "Quarantine" }
    SetUnscanned = { Type = "Pass", Result = "UNSCANNED", ResultPath = "$.quarantine_reason", Next = "Quarantine" }
    Quarantine = {
      Type           = "Task"
      Resource       = local.invoke
      Parameters     = { FunctionName = local.fn["quarantine_document"], "Payload.$" = "$" }
      ResultSelector = { "out.$" = "$.Payload" }
      ResultPath     = "$.quarantine"
      Retry          = local.retry_lambda
      Catch          = local.to_failure
      Next           = "Quarantined"
    }
    Quarantined = { Type = "Succeed" } # terminal, handled outcome; security topic notified

    RegisterDocument = {
      Type           = "Task"
      Resource       = local.invoke
      Parameters     = { FunctionName = local.fn["register_document"], "Payload.$" = "$" }
      ResultSelector = { "out.$" = "$.Payload" }
      ResultPath     = "$.registration"
      Retry          = local.retry_lambda
      Catch          = local.to_failure
      Next           = "DuplicateChoice"
    }
    DuplicateChoice = {
      Type    = "Choice"
      Choices = [{ Variable = "$.registration.out.outcome", StringEquals = "EXACT_DUPLICATE", Next = "SetDuplicate" }]
      Default = "StartExtraction"
    }
    SetDuplicate = { Type = "Pass", Result = "DUPLICATE", ResultPath = "$.finalize_mode", Next = "FinalizeDocument" }

    StartExtraction = {
      Type           = "Task"
      Resource       = "arn:aws:states:::lambda:invoke.waitForTaskToken"
      Parameters     = { FunctionName = local.fn["textract_start"], Payload = { "input.$" = "$", "task_token.$" = "$$.Task.Token" } }
      ResultPath     = "$.extraction_job"
      TimeoutSeconds = var.textract_timeout_seconds
      Retry          = local.retry_lambda
      Catch          = local.to_failure
      Next           = "PostprocessExtraction"
    }
    PostprocessExtraction = {
      Type           = "Task"
      Resource       = local.invoke
      Parameters     = { FunctionName = local.fn["extraction_postprocess"], "Payload.$" = "$" }
      ResultSelector = { "out.$" = "$.Payload" }
      ResultPath     = "$.extraction"
      Retry          = local.retry_lambda
      Catch          = local.to_failure
      Next           = "Classify"
    }
    Classify = {
      Type           = "Task"
      Resource       = local.invoke
      Parameters     = { FunctionName = local.fn["classify_document"], "Payload.$" = "$" }
      ResultSelector = { "out.$" = "$.Payload" }
      ResultPath     = "$.classification"
      Retry          = local.retry_lambda
      Catch          = local.to_failure
      Next           = "ValidateMetadata"
    }
    ValidateMetadata = {
      Type           = "Task"
      Resource       = local.invoke
      Parameters     = { FunctionName = local.fn["validate_metadata"], "Payload.$" = "$" }
      ResultSelector = { "out.$" = "$.Payload" }
      ResultPath     = "$.metadata"
      Retry          = local.retry_lambda
      Catch          = local.to_failure
      Next           = "ReviewChoice"
    }
    ReviewChoice = {
      Type    = "Choice"
      Choices = [{ Variable = "$.metadata.out.review_required", BooleanEquals = true, Next = "HumanReview" }]
      Default = "AssociateCase"
    }

    HumanReview = {
      Type     = "Task"
      Resource = "arn:aws:states:::sqs:sendMessage.waitForTaskToken"
      Parameters = {
        QueueUrl = var.review_queue_url
        MessageBody = {
          "document_id.$"    = "$.document_id"
          "correlation_id.$" = "$.correlation_id"
          "reasons.$"        = "$.metadata.out.reasons"
          "task_token.$"     = "$$.Task.Token"
        }
      }
      ResultPath     = "$.review"
      TimeoutSeconds = var.max_review_age_hours * 3600
      Catch = [
        { ErrorEquals = ["States.Timeout"], ResultPath = "$.error", Next = "ReviewTimedOut" },
        { ErrorEquals = ["States.ALL"], ResultPath = "$.error", Next = "HandleFailure" }
      ]
      Next = "ReviewDecision"
    }
    ReviewTimedOut = { Type = "Pass", Result = { Error = "ReviewTimeout" }, ResultPath = "$.error", Next = "HandleFailure" }
    ReviewDecision = {
      Type = "Choice"
      Choices = [
        { Variable = "$.review.decision", StringEquals = "APPROVED", Next = "AssociateCase" },
        { Variable = "$.review.decision", StringEquals = "REJECTED", Next = "SetRejected" }
      ]
      Default = "HandleFailure"
    }
    SetRejected = { Type = "Pass", Result = "REJECTED", ResultPath = "$.finalize_mode", Next = "FinalizeDocument" }

    AssociateCase = {
      Type           = "Task"
      Resource       = local.invoke
      Parameters     = { FunctionName = local.fn["associate_case"], "Payload.$" = "$" }
      ResultSelector = { "out.$" = "$.Payload" }
      ResultPath     = "$.association"
      Retry          = local.retry_lambda
      Catch          = local.to_failure
      Next           = "IndexDocument"
    }
    IndexDocument = {
      Type           = "Task"
      Resource       = local.invoke
      Parameters     = { FunctionName = local.fn["index_document"], "Payload.$" = "$" }
      ResultSelector = { "out.$" = "$.Payload" }
      ResultPath     = "$.indexing"
      Retry = [{
        ErrorEquals     = ["States.ALL"]
        IntervalSeconds = 5
        MaxAttempts     = 4
        BackoffRate     = 2
        JitterStrategy  = "FULL"
      }]
      Catch = [{ ErrorEquals = ["States.ALL"], ResultPath = "$.index_error", Next = "SetCompletedIndexPending" }]
      Next  = "SetCompleted"
    }
    SetCompletedIndexPending = { Type = "Pass", Result = "COMPLETED", ResultPath = "$.finalize_mode", Next = "FinalizeDocument" }
    SetCompleted             = { Type = "Pass", Result = "COMPLETED", ResultPath = "$.finalize_mode", Next = "FinalizeDocument" }

    FinalizeDocument = {
      Type           = "Task"
      Resource       = local.invoke
      Parameters     = { FunctionName = local.fn["finalize_document"], "Payload.$" = "$" }
      ResultSelector = { "out.$" = "$.Payload" }
      ResultPath     = "$.final"
      Retry          = local.retry_lambda
      Catch          = local.to_failure
      End            = true
    }

    HandleFailure = {
      Type           = "Task"
      Resource       = local.invoke
      Parameters     = { FunctionName = local.fn["handle_failure"], "Payload.$" = "$" }
      ResultSelector = { "out.$" = "$.Payload" }
      ResultPath     = "$.failure"
      Retry          = local.retry_lambda
      Catch          = [{ ErrorEquals = ["States.ALL"], ResultPath = "$.failure_error", Next = "WorkflowFailed" }]
      Next           = "WorkflowFailed"
    }
    WorkflowFailed = { Type = "Fail", Error = "DocumentProcessingFailed", Cause = "See failure category on the document record; manual runbook required." }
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

resource "aws_cloudwatch_log_group" "sfn" {
  name              = "/aws/vendedlogs/states/${var.state_machine_name}"
  retention_in_days = var.log_retention_days
  kms_key_id        = var.kms_key_arn
}

resource "aws_sfn_state_machine" "document" {
  name     = var.state_machine_name
  role_arn = var.sfn_role_arn
  type     = "STANDARD"

  definition = jsonencode({
    Comment = "DocuLaw document lifecycle: validate, scan, register, extract, classify, review, index, finalise"
    StartAt = "ValidateFile"
    States  = local.states
  })

  logging_configuration {
    level                  = "ALL"
    include_execution_data = false # state holds identifiers only; keep it out of logs regardless
    log_destination        = "${aws_cloudwatch_log_group.sfn.arn}:*"
  }

  tracing_configuration {
    enabled = var.enable_xray
  }

  depends_on = [module.fn]
}

# ---- Legal hold API route (records managers / admins) ----
resource "aws_apigatewayv2_integration" "legal_hold" {
  api_id                 = var.api_id
  integration_type       = "AWS_PROXY"
  integration_uri        = module.fn["legal_hold"].invoke_arn
  payload_format_version = "2.0"
}

resource "aws_apigatewayv2_route" "legal_hold" {
  api_id             = var.api_id
  route_key          = "PUT /documents/{documentId}/legal-hold"
  target             = "integrations/${aws_apigatewayv2_integration.legal_hold.id}"
  authorization_type = "JWT"
  authorizer_id      = var.authorizer_id
}

resource "aws_lambda_permission" "legal_hold" {
  statement_id  = "AllowApiGatewayInvoke"
  action        = "lambda:InvokeFunction"
  function_name = module.fn["legal_hold"].name
  principal     = "apigateway.amazonaws.com"
  source_arn    = "${var.api_execution_arn}/*/*"
}
