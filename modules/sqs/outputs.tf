output "queue_arns" {
  value = merge(
    { for k, q in aws_sqs_queue.main : k => q.arn },
    { for k, q in aws_sqs_queue.dlq : k => q.arn }
  )
}

output "queue_urls" {
  value = merge(
    { for k, q in aws_sqs_queue.main : k => q.id },
    { for k, q in aws_sqs_queue.dlq : k => q.id }
  )
}
