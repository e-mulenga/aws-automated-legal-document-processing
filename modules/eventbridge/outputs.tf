output "intake_rule_arn" {
  value = aws_cloudwatch_event_rule.intake_object_created.arn
}

output "event_bus_arn" {
  value = aws_cloudwatch_event_bus.domain.arn
}
