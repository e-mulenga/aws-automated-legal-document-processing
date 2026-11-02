output "function_arns" {
  value = { for k, f in module.fn : k => f.arn }
}

output "athena_workgroup" {
  value = aws_athena_workgroup.audit.name
}

output "opensearch_domain_name" {
  value = var.enable_opensearch ? aws_opensearch_domain.this[0].domain_name : null
}
