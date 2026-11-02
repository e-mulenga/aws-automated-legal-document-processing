output "table_arns" {
  value = {
    documents    = aws_dynamodb_table.documents.arn
    idempotency  = aws_dynamodb_table.idempotency.arn
    cases        = aws_dynamodb_table.cases.arn
    review_tasks = aws_dynamodb_table.review_tasks.arn
  }
}
