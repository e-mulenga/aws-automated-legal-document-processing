# ============================================================
# Module: search
#  - Optional managed OpenSearch domain (full-text + facets + highlighting)
#  - index_document / search_api functions. Authorisation (tenant, case,
#    confidentiality) is enforced SERVER-SIDE in search_api before any
#    query runs or any metadata/snippet is returned.
#  - Athena + Glue over the audit bucket for analytical/audit queries
# OpenSearch is off by default: without it search uses DynamoDB metadata
# indexes and rejects free-text queries explicitly.
# ============================================================

locals {
  functions = {
    index_document = {
      description = "Indexes an approved document (metadata + text) into OpenSearch."
      handler     = "search.index_document"
      memory      = 512
      timeout     = 60
    }
    search_api = {
      description = "Authorised metadata and full-text search."
      handler     = "search.search_api"
      memory      = 512
      timeout     = 20
    }
  }

  db_name  = replace("${var.name_prefix}_audit", "-", "_")
  vpc_mode = var.enable_opensearch && var.endpoint_mode == "vpc"
  endpoint = var.enable_opensearch ? "https://${aws_opensearch_domain.this[0].endpoint}" : ""
}

# ---------------- OpenSearch (optional) ----------------
resource "aws_security_group" "search_clients" {
  count       = local.vpc_mode ? 1 : 0
  name        = "${var.name_prefix}-search-clients"
  description = "Search Lambdas"
  vpc_id      = var.vpc_id

  egress {
    description = "HTTPS to OpenSearch / AWS APIs (requires NAT or VPC endpoints from the Landing Zone)"
    from_port   = 443
    to_port     = 443
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }
}

resource "aws_security_group" "opensearch" {
  count       = local.vpc_mode ? 1 : 0
  name        = "${var.name_prefix}-opensearch"
  description = "OpenSearch domain: HTTPS from search Lambdas only"
  vpc_id      = var.vpc_id

  ingress {
    description     = "HTTPS from search Lambdas"
    from_port       = 443
    to_port         = 443
    protocol        = "tcp"
    security_groups = [aws_security_group.search_clients[0].id]
  }
}

resource "aws_opensearch_domain" "this" {
  count          = var.enable_opensearch ? 1 : 0
  domain_name    = var.domain_name
  engine_version = "OpenSearch_2.13"

  cluster_config {
    instance_type          = var.instance_type
    instance_count         = var.instance_count
    zone_awareness_enabled = var.instance_count > 1

    dynamic "zone_awareness_config" {
      for_each = var.instance_count > 1 ? [1] : []
      content {
        availability_zone_count = 2
      }
    }
  }

  ebs_options {
    ebs_enabled = true
    volume_type = "gp3"
    volume_size = var.volume_gb
  }

  encrypt_at_rest {
    enabled    = true
    kms_key_id = var.kms_key_arn
  }

  node_to_node_encryption {
    enabled = true
  }

  domain_endpoint_options {
    enforce_https       = true
    tls_security_policy = "Policy-Min-TLS-1-2-2019-07"
  }

  dynamic "vpc_options" {
    for_each = local.vpc_mode ? [1] : []
    content {
      subnet_ids         = slice(var.subnet_ids, 0, min(2, length(var.subnet_ids)))
      security_group_ids = [aws_security_group.opensearch[0].id]
    }
  }

  # IAM-only access limited to the two search roles. Document-level security
  # is enforced by the API layer (see docs/search-design.md).
  access_policies = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { AWS = values(var.search_role_arns) }
      Action    = "es:ESHttp*"
      Resource  = "arn:${var.partition}:es:${var.region}:${var.account_id}:domain/${var.domain_name}/*"
    }]
  })

  snapshot_options {
    automated_snapshot_start_hour = 1
  }
}

# ---------------- Functions ----------------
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
  environment        = merge(var.environment, { OPENSEARCH_ENDPOINT = local.endpoint })
  log_retention_days = var.log_retention_days
  kms_key_arn        = var.kms_key_arn_lambda
  enable_xray        = var.enable_xray
  subnet_ids         = local.vpc_mode ? slice(var.subnet_ids, 0, min(2, length(var.subnet_ids))) : []
  security_group_ids = local.vpc_mode ? [aws_security_group.search_clients[0].id] : []
}

resource "aws_apigatewayv2_integration" "search_api" {
  api_id                 = var.api_id
  integration_type       = "AWS_PROXY"
  integration_uri        = module.fn["search_api"].invoke_arn
  payload_format_version = "2.0"
}

resource "aws_apigatewayv2_route" "search" {
  for_each = toset(["POST /search", "GET /documents/{documentId}"])

  api_id             = var.api_id
  route_key          = each.key
  target             = "integrations/${aws_apigatewayv2_integration.search_api.id}"
  authorization_type = "JWT"
  authorizer_id      = var.authorizer_id
}

resource "aws_lambda_permission" "search_api" {
  statement_id  = "AllowApiGatewayInvoke"
  action        = "lambda:InvokeFunction"
  function_name = module.fn["search_api"].name
  principal     = "apigateway.amazonaws.com"
  source_arn    = "${var.api_execution_arn}/*/*"
}

# ---------------- Athena + Glue (audit analytics) ----------------
resource "aws_s3_bucket" "athena_results" {
  bucket        = var.athena_results_bucket_name
  force_destroy = var.force_destroy
}

resource "aws_s3_bucket_server_side_encryption_configuration" "athena_results" {
  bucket = aws_s3_bucket.athena_results.id

  rule {
    bucket_key_enabled = true
    apply_server_side_encryption_by_default {
      sse_algorithm     = "aws:kms"
      kms_master_key_id = var.analytics_kms_key_arn
    }
  }
}

resource "aws_s3_bucket_public_access_block" "athena_results" {
  bucket                  = aws_s3_bucket.athena_results.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_ownership_controls" "athena_results" {
  bucket = aws_s3_bucket.athena_results.id

  rule {
    object_ownership = "BucketOwnerEnforced"
  }
}

resource "aws_s3_bucket_lifecycle_configuration" "athena_results" {
  bucket = aws_s3_bucket.athena_results.id

  rule {
    id     = "expire-query-results"
    status = "Enabled"
    filter {}

    expiration {
      days = 30
    }
  }
}

resource "aws_s3_bucket_policy" "athena_results" {
  bucket = aws_s3_bucket.athena_results.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Sid       = "DenyInsecureTransport"
      Effect    = "Deny"
      Principal = "*"
      Action    = "s3:*"
      Resource  = [aws_s3_bucket.athena_results.arn, "${aws_s3_bucket.athena_results.arn}/*"]
      Condition = { Bool = { "aws:SecureTransport" = "false" } }
    }]
  })

  depends_on = [aws_s3_bucket_public_access_block.athena_results]
}

resource "aws_glue_catalog_database" "audit" {
  name        = local.db_name
  description = "DocuLaw audit events (no document content)"
}

resource "aws_glue_catalog_table" "audit_events" {
  name          = "audit_events"
  database_name = aws_glue_catalog_database.audit.name
  table_type    = "EXTERNAL_TABLE"

  parameters = {
    EXTERNAL                      = "TRUE"
    "projection.enabled"          = "true"
    "projection.dt.type"          = "date"
    "projection.dt.format"        = "yyyy-MM-dd"
    "projection.dt.range"         = "2026-01-01,NOW"
    "projection.dt.interval"      = "1"
    "projection.dt.interval.unit" = "DAYS"
    "storage.location.template"   = "s3://${var.audit_bucket_name}/audit/dt=$${dt}/"
  }

  partition_keys {
    name = "dt"
    type = "string"
  }

  storage_descriptor {
    location      = "s3://${var.audit_bucket_name}/audit/"
    input_format  = "org.apache.hadoop.mapred.TextInputFormat"
    output_format = "org.apache.hadoop.hive.ql.io.HiveIgnoreKeyTextOutputFormat"

    ser_de_info {
      serialization_library = "org.openx.data.jsonserde.JsonSerDe"
    }

    dynamic "columns" {
      for_each = ["event_time", "event_type", "document_id", "case_id", "actor", "correlation_id", "status", "detail"]
      content {
        name = columns.value
        type = "string"
      }
    }
  }
}

resource "aws_athena_workgroup" "audit" {
  name          = "${var.name_prefix}-audit"
  force_destroy = var.force_destroy

  configuration {
    enforce_workgroup_configuration    = true
    publish_cloudwatch_metrics_enabled = true
    bytes_scanned_cutoff_per_query     = 10737418240 # 10 GiB cost guardrail

    result_configuration {
      output_location = "s3://${aws_s3_bucket.athena_results.id}/results/"

      encryption_configuration {
        encryption_option = var.analytics_kms_key_arn == null ? "SSE_S3" : "SSE_KMS"
        kms_key_arn       = var.analytics_kms_key_arn
      }
    }
  }
}

resource "aws_athena_named_query" "this" {
  for_each = fileset(var.queries_dir, "**/*.sql")

  name      = "${var.name_prefix}-${replace(replace(each.value, "/", "-"), ".sql", "")}"
  workgroup = aws_athena_workgroup.audit.id
  database  = aws_glue_catalog_database.audit.name
  query     = replace(file("${var.queries_dir}/${each.value}"), "{{database}}", aws_glue_catalog_database.audit.name)
}
