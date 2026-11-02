# ============================================================
# Module: human-review
# Custom review application backend (Amazon A2I was evaluated; see
# architecture/service-selection-rationale.md). Pattern:
#   Step Functions --SQS(waitForTaskToken)--> review_intake --> review_tasks
#   reviewers use /reviews APIs; decision calls SendTaskSuccess
#   review_escalation (schedule) flags tasks past max age
# Controls: group authorisation, tenant + clearance checks, separation of
# duties (uploader cannot review own document), audit of every action.
# ============================================================

locals {
  functions = {
    review_intake = {
      description = "Creates review tasks from workflow requests."
      handler     = "review.review_intake"
      memory      = 256
      timeout     = 30
    }
    review_api = {
      description = "Review queue API: list, claim, approve/reject with corrections."
      handler     = "review.review_api"
      memory      = 256
      timeout     = 15
    }
    review_escalation = {
      description = "Escalates overdue review tasks."
      handler     = "review.review_escalation"
      memory      = 256
      timeout     = 60
    }
  }

  routes = {
    "GET /reviews"                      = "review_api"
    "GET /reviews/{reviewId}"           = "review_api"
    "POST /reviews/{reviewId}/claim"    = "review_api"
    "POST /reviews/{reviewId}/decision" = "review_api"
  }
}

resource "aws_lambda_event_source_mapping" "review_intake" {
  event_source_arn        = var.review_queue_arn
  function_name           = module.fn["review_intake"].arn
  batch_size              = 5
  function_response_types = ["ReportBatchItemFailures"]
}

resource "aws_apigatewayv2_integration" "review_api" {
  api_id                 = var.api_id
  integration_type       = "AWS_PROXY"
  integration_uri        = module.fn["review_api"].invoke_arn
  payload_format_version = "2.0"
}

resource "aws_apigatewayv2_route" "review" {
  for_each = local.routes

  api_id             = var.api_id
  route_key          = each.key
  target             = "integrations/${aws_apigatewayv2_integration.review_api.id}"
  authorization_type = "JWT"
  authorizer_id      = var.authorizer_id
}

resource "aws_lambda_permission" "review_api" {
  statement_id  = "AllowApiGatewayInvoke"
  action        = "lambda:InvokeFunction"
  function_name = module.fn["review_api"].name
  principal     = "apigateway.amazonaws.com"
  source_arn    = "${var.api_execution_arn}/*/*"
}

resource "aws_cloudwatch_event_rule" "escalation" {
  name                = "${var.name_prefix}-review-escalation"
  description         = "Check for overdue human-review tasks."
  schedule_expression = "rate(15 minutes)"
}

resource "aws_cloudwatch_event_target" "escalation" {
  rule      = aws_cloudwatch_event_rule.escalation.name
  target_id = "review-escalation"
  arn       = module.fn["review_escalation"].arn
}

resource "aws_lambda_permission" "escalation" {
  statement_id  = "AllowEventBridgeSchedule"
  action        = "lambda:InvokeFunction"
  function_name = module.fn["review_escalation"].name
  principal     = "events.amazonaws.com"
  source_arn    = aws_cloudwatch_event_rule.escalation.arn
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

