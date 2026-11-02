# ============================================================
# Module: eventbridge
# ============================================================
#  - default bus: S3 intake object events -> SQS ingest queue (buffered)
#  - default bus: GuardDuty malware scan results -> security topic
#  - default bus: Step Functions failures -> alerts topic
#  - custom bus : domain events (Document.*) -> events topic, optional archive
# ============================================================

resource "aws_cloudwatch_event_rule" "intake_object_created" {
  name        = "${var.name_prefix}-intake-object-created"
  description = "S3 intake uploads are buffered through SQS before orchestration."

  event_pattern = jsonencode({
    source        = ["aws.s3"]
    "detail-type" = ["Object Created"]
    detail        = { bucket = { name = [var.intake_bucket_name] } }
  })
}

resource "aws_cloudwatch_event_target" "intake_to_sqs" {
  rule      = aws_cloudwatch_event_rule.intake_object_created.name
  target_id = "ingest-queue"
  arn       = var.ingest_queue_arn

  dead_letter_config {
    arn = var.events_dlq_arn
  }

  retry_policy {
    maximum_event_age_in_seconds = 3600
    maximum_retry_attempts       = 10
  }
}

resource "aws_cloudwatch_event_rule" "malware_scan_result" {
  name        = "${var.name_prefix}-malware-scan-result"
  description = "GuardDuty Malware Protection for S3 results on the intake bucket."

  event_pattern = jsonencode({
    source        = ["aws.guardduty"]
    "detail-type" = ["GuardDuty Malware Protection Object Scan Result"]
    detail        = { s3ObjectDetails = { bucketName = [var.intake_bucket_name] } }
  })
}

resource "aws_cloudwatch_event_target" "malware_to_security" {
  rule      = aws_cloudwatch_event_rule.malware_scan_result.name
  target_id = "security-topic"
  arn       = var.security_topic_arn

  # Identifiers and status only
  input_transformer {
    input_paths = {
      status = "$.detail.scanResultDetails.scanResultStatus"
      key    = "$.detail.s3ObjectDetails.objectKey"
      time   = "$.time"
    }
    input_template = "{\"event\":\"MALWARE_SCAN_RESULT\",\"status\":<status>,\"objectKey\":<key>,\"time\":<time>}"
  }
}

resource "aws_cloudwatch_event_rule" "workflow_failed" {
  name        = "${var.name_prefix}-workflow-failed"
  description = "Document workflow executions that failed, timed out or were aborted."

  event_pattern = jsonencode({
    source        = ["aws.states"]
    "detail-type" = ["Step Functions Execution Status Change"]
    detail = {
      status          = ["FAILED", "TIMED_OUT", "ABORTED"]
      stateMachineArn = [var.state_machine_arn]
    }
  })
}

resource "aws_cloudwatch_event_target" "workflow_failed_to_alerts" {
  rule      = aws_cloudwatch_event_rule.workflow_failed.name
  target_id = "alerts-topic"
  arn       = var.alerts_topic_arn

  input_transformer {
    input_paths = {
      status = "$.detail.status"
      name   = "$.detail.name"
      time   = "$.time"
    }
    input_template = "{\"event\":\"WORKFLOW_EXECUTION_PROBLEM\",\"status\":<status>,\"execution\":<name>,\"time\":<time>}"
  }
}

resource "aws_cloudwatch_event_bus" "domain" {
  name = var.event_bus_name
}

resource "aws_cloudwatch_event_rule" "domain_events" {
  name           = "${var.name_prefix}-domain-events"
  event_bus_name = aws_cloudwatch_event_bus.domain.name
  description    = "Document lifecycle events (processed, review required, quarantined, legal hold, duplicate)."

  event_pattern = jsonencode({
    source        = ["doculaw.documents"]
    "detail-type" = [{ prefix = "Document." }]
  })
}

resource "aws_cloudwatch_event_target" "domain_to_events_topic" {
  rule           = aws_cloudwatch_event_rule.domain_events.name
  event_bus_name = aws_cloudwatch_event_bus.domain.name
  target_id      = "events-topic"
  arn            = var.events_topic_arn
}

resource "aws_cloudwatch_event_archive" "domain" {
  count            = var.enable_archive ? 1 : 0
  name             = "${var.name_prefix}-domain-archive"
  event_source_arn = aws_cloudwatch_event_bus.domain.arn
  retention_days   = 365
}
