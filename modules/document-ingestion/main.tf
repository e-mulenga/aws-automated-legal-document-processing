# ============================================================
# Module: document-ingestion
# Cognito (users, groups, MFA) + HTTP API (JWT authoriser) + functions:
#   upload_api    issues a short-lived presigned PUT bound to checksum/metadata
#   download_api  authorises and issues a short-lived presigned GET
#   ingest_trigger SQS -> Step Functions (deterministic execution names)
# Optional channels (Transfer Family SFTP, SES inbound email) are
# documented in docs/technical-design.md and NOT deployed by this module.
# ============================================================

locals {
  functions = {
    upload_api = {
      description = "Authorises the caller and issues a controlled upload URL."
      handler     = "ingestion.upload_api"
      memory      = 256
      timeout     = 15
    }
    download_api = {
      description = "Authorises the caller and issues a time-limited download URL."
      handler     = "ingestion.download_api"
      memory      = 256
      timeout     = 15
    }
    ingest_trigger = {
      description = "Starts the document workflow from buffered S3 events."
      handler     = "ingestion.ingest_trigger"
      memory      = 256
      timeout     = 60
    }
  }

  groups = {
    attorney          = "Attorneys — privileged-level access to authorised matters"
    paralegal         = "Paralegals — confidential-level access to authorised matters"
    reviewer          = "Human reviewers — review queue access"
    "records-manager" = "Records managers — legal hold and retention"
    admin             = "Platform administrators"
  }
}

# ---------------- Cognito ----------------
resource "aws_cognito_user_pool" "this" {
  name                     = "${var.name_prefix}-users"
  mfa_configuration        = var.mfa_configuration
  deletion_protection      = var.deletion_protection ? "ACTIVE" : "INACTIVE"
  username_attributes      = ["email"]
  auto_verified_attributes = ["email"]

  admin_create_user_config {
    allow_admin_create_user_only = true # no self sign-up for a legal platform
  }

  password_policy {
    minimum_length                   = 14
    require_lowercase                = true
    require_uppercase                = true
    require_numbers                  = true
    require_symbols                  = true
    temporary_password_validity_days = 3
  }

  software_token_mfa_configuration {
    enabled = true
  }

  account_recovery_setting {
    recovery_mechanism {
      name     = "verified_email"
      priority = 1
    }
  }

  schema {
    name                     = "tenant_id"
    attribute_data_type      = "String"
    developer_only_attribute = false
    mutable                  = false # tenant binding cannot be changed by the user
    required                 = false
    string_attribute_constraints {
      min_length = 1
      max_length = 64
    }
  }
}

resource "aws_cognito_user_group" "this" {
  for_each     = local.groups
  name         = each.key
  description  = each.value
  user_pool_id = aws_cognito_user_pool.this.id
}

resource "aws_cognito_user_pool_client" "api" {
  name         = "${var.name_prefix}-api-client"
  user_pool_id = aws_cognito_user_pool.this.id

  generate_secret                      = false
  explicit_auth_flows                  = ["ALLOW_USER_SRP_AUTH", "ALLOW_REFRESH_TOKEN_AUTH"]
  prevent_user_existence_errors        = "ENABLED"
  allowed_oauth_flows_user_pool_client = false
  access_token_validity                = 30
  id_token_validity                    = 30
  refresh_token_validity               = 12

  token_validity_units {
    access_token  = "minutes"
    id_token      = "minutes"
    refresh_token = "hours"
  }

  read_attributes  = ["email", "custom:tenant_id"]
  write_attributes = ["email"]
}

# ---------------- HTTP API ----------------
resource "aws_cloudwatch_log_group" "api" {
  name              = "/aws/apigateway/${var.name_prefix}-api"
  retention_in_days = var.log_retention_days
  kms_key_id        = var.kms_key_arn
}

resource "aws_apigatewayv2_api" "this" {
  name          = "${var.name_prefix}-api"
  protocol_type = "HTTP"
  description   = "DocuLaw document API — upload, download, review, search, legal hold"
}

resource "aws_apigatewayv2_authorizer" "jwt" {
  api_id           = aws_apigatewayv2_api.this.id
  authorizer_type  = "JWT"
  name             = "cognito-jwt"
  identity_sources = ["$request.header.Authorization"]

  jwt_configuration {
    audience = [aws_cognito_user_pool_client.api.id]
    issuer   = "https://cognito-idp.${var.region}.amazonaws.com/${aws_cognito_user_pool.this.id}"
  }
}

resource "aws_apigatewayv2_stage" "default" {
  api_id      = aws_apigatewayv2_api.this.id
  name        = "$default"
  auto_deploy = true

  default_route_settings {
    throttling_rate_limit  = var.throttle_rate_limit
    throttling_burst_limit = var.throttle_burst_limit
  }

  # Request metadata only: no bodies, no tokens, no source IPs
  access_log_settings {
    destination_arn = aws_cloudwatch_log_group.api.arn
    format = jsonencode({
      requestId    = "$context.requestId"
      routeKey     = "$context.routeKey"
      status       = "$context.status"
      latencyMs    = "$context.responseLatency"
      integration  = "$context.integrationErrorMessage"
      principalSub = "$context.authorizer.claims.sub"
    })
  }
}

resource "aws_apigatewayv2_integration" "fn" {
  for_each = toset(["upload_api", "download_api"])

  api_id                 = aws_apigatewayv2_api.this.id
  integration_type       = "AWS_PROXY"
  integration_uri        = module.fn[each.key].invoke_arn
  payload_format_version = "2.0"
}

resource "aws_apigatewayv2_route" "upload" {
  api_id             = aws_apigatewayv2_api.this.id
  route_key          = "POST /uploads"
  target             = "integrations/${aws_apigatewayv2_integration.fn["upload_api"].id}"
  authorization_type = "JWT"
  authorizer_id      = aws_apigatewayv2_authorizer.jwt.id
}

resource "aws_apigatewayv2_route" "download" {
  api_id             = aws_apigatewayv2_api.this.id
  route_key          = "POST /documents/{documentId}/download-url"
  target             = "integrations/${aws_apigatewayv2_integration.fn["download_api"].id}"
  authorization_type = "JWT"
  authorizer_id      = aws_apigatewayv2_authorizer.jwt.id
}

resource "aws_lambda_permission" "api" {
  for_each = toset(["upload_api", "download_api"])

  statement_id  = "AllowApiGatewayInvoke"
  action        = "lambda:InvokeFunction"
  function_name = module.fn[each.key].name
  principal     = "apigateway.amazonaws.com"
  source_arn    = "${aws_apigatewayv2_api.this.execution_arn}/*/*"
}

# ---------------- SQS -> ingest_trigger ----------------
resource "aws_lambda_event_source_mapping" "ingest" {
  event_source_arn        = var.ingest_queue_arn
  function_name           = module.fn["ingest_trigger"].arn
  batch_size              = 10
  function_response_types = ["ReportBatchItemFailures"]

  scaling_config {
    maximum_concurrency = var.ingest_max_concurrency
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

