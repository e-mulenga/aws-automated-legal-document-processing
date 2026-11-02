output "bucket_arns" {
  value = { for k, b in aws_s3_bucket.this : k => b.arn }
}

output "bucket_ids" {
  value = { for k, b in aws_s3_bucket.this : k => b.id }
}

output "dr_bucket_arns" {
  value = { for k, b in aws_s3_bucket.dr : k => b.arn }
}
