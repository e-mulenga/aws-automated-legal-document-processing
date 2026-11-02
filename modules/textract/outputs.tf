output "function_arns" {
  value = merge(
    { for k, f in module.fn : k => f.arn },
    { textract_complete = module.fn_complete.arn }
  )
}

output "staging_bucket_arn" {
  value = aws_s3_bucket.staging.arn
}

output "role_arn" {
  value = aws_iam_role.textract_publish.arn
}

output "topic_arn" {
  value = aws_sns_topic.completion.arn
}
