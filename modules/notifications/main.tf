# ============================================================
# Module: notifications — SNS topics (events / security / alerts)
# ============================================================
# Messages carry identifiers and statuses only — never document text,
# party names or other legal content.
# Dev/test: topics are unencrypted because EventBridge and CloudWatch
# cannot publish to topics using the AWS-managed aws/sns key. This is an
# accepted, documented trade-off (no sensitive content is ever published).
# Prod: Landing Zone CMK; its key policy must allow events.amazonaws.com
# and cloudwatch.amazonaws.com (Landing Zone dependency).
# ============================================================

resource "aws_sns_topic" "this" {
  for_each = var.topic_names

  name              = each.value
  kms_master_key_id = var.kms_key_arn
}

resource "aws_sns_topic_policy" "this" {
  for_each = aws_sns_topic.this
  arn      = each.value.arn

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid       = "AllowAwsServicesInAccount"
        Effect    = "Allow"
        Principal = { Service = ["events.amazonaws.com", "cloudwatch.amazonaws.com", "budgets.amazonaws.com"] }
        Action    = "sns:Publish"
        Resource  = each.value.arn
        Condition = { StringEquals = { "aws:SourceAccount" = var.account_id } }
      },
      {
        Sid       = "AllowOwnerAdmin"
        Effect    = "Allow"
        Principal = { AWS = "arn:${var.partition}:iam::${var.account_id}:root" }
        Action    = ["sns:Publish", "sns:Subscribe", "sns:GetTopicAttributes", "sns:SetTopicAttributes", "sns:ListSubscriptionsByTopic"]
        Resource  = each.value.arn
      },
      {
        Sid       = "DenyInsecureTransport"
        Effect    = "Deny"
        Principal = "*"
        Action    = "sns:Publish"
        Resource  = each.value.arn
        Condition = { Bool = { "aws:SecureTransport" = "false" } }
      }
    ]
  })
}

# Email subscriptions (addresses come from variables — never hardcoded)
resource "aws_sns_topic_subscription" "email" {
  for_each = {
    for pair in setproduct(keys(var.topic_names), var.emails) :
    "${pair[0]}-${pair[1]}" => { topic = pair[0], email = pair[1] }
    if pair[0] != "events"
  }

  topic_arn = aws_sns_topic.this[each.value.topic].arn
  protocol  = "email"
  endpoint  = each.value.email
}
