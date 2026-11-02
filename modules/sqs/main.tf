# ============================================================
# Module: sqs — durable buffering + dead-letter queues
# ============================================================
# Standard queues: duplicates are absorbed by idempotency controls
# (conditional DynamoDB writes, deterministic Step Functions execution
# names), so FIFO throughput limits are not justified (see ADR-003).
# ============================================================

locals {
  queues = {
    ingest = { dlq = "ingest_dlq", visibility = 360, max_receive = 5, retention = 345600 }
    review = { dlq = "review_dlq", visibility = 60, max_receive = 5, retention = 1209600 }
  }
  dlqs = ["ingest_dlq", "review_dlq", "events_dlq"]
}

resource "aws_sqs_queue" "dlq" {
  for_each = toset(local.dlqs)

  name                      = var.queue_names[each.key]
  message_retention_seconds = 1209600
  sqs_managed_sse_enabled   = var.kms_key_arn == null ? true : null
  kms_master_key_id         = var.kms_key_arn
}

resource "aws_sqs_queue" "main" {
  for_each = local.queues

  name                       = var.queue_names[each.key]
  visibility_timeout_seconds = each.value.visibility
  message_retention_seconds  = each.value.retention
  receive_wait_time_seconds  = 20
  sqs_managed_sse_enabled    = var.kms_key_arn == null ? true : null
  kms_master_key_id          = var.kms_key_arn

  redrive_policy = jsonencode({
    deadLetterTargetArn = aws_sqs_queue.dlq[each.value.dlq].arn
    maxReceiveCount     = each.value.max_receive
  })
}

resource "aws_sqs_queue_redrive_allow_policy" "dlq" {
  for_each  = local.queues
  queue_url = aws_sqs_queue.dlq[each.value.dlq].id

  redrive_allow_policy = jsonencode({
    redrivePermission = "byQueue"
    sourceQueueArns   = [aws_sqs_queue.main[each.key].arn]
  })
}

resource "aws_sqs_queue_policy" "ingest" {
  queue_url = aws_sqs_queue.main["ingest"].id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid       = "AllowEventBridgeRule"
        Effect    = "Allow"
        Principal = { Service = "events.amazonaws.com" }
        Action    = "sqs:SendMessage"
        Resource  = aws_sqs_queue.main["ingest"].arn
        Condition = { ArnEquals = { "aws:SourceArn" = var.intake_rule_arn } }
      },
      {
        Sid       = "DenyInsecureTransport"
        Effect    = "Deny"
        Principal = "*"
        Action    = "sqs:*"
        Resource  = aws_sqs_queue.main["ingest"].arn
        Condition = { Bool = { "aws:SecureTransport" = "false" } }
      }
    ]
  })
}

resource "aws_sqs_queue_policy" "events_dlq" {
  queue_url = aws_sqs_queue.dlq["events_dlq"].id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Sid       = "AllowEventBridgeDeadLetters"
      Effect    = "Allow"
      Principal = { Service = "events.amazonaws.com" }
      Action    = "sqs:SendMessage"
      Resource  = aws_sqs_queue.dlq["events_dlq"].arn
      Condition = { ArnEquals = { "aws:SourceArn" = var.intake_rule_arn } }
    }]
  })
}
