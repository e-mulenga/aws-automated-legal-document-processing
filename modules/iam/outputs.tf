output "lambda_role_arns" {
  value = { for k, r in aws_iam_role.lambda : k => r.arn }
}

output "sfn_role_arn" {
  value = aws_iam_role.sfn.arn
}
