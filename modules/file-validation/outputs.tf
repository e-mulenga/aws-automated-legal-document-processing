output "function_arns" {
  value = { for k, f in module.fn : k => f.arn }
}
