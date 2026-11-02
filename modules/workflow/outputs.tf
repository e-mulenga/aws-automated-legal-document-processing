output "state_machine_arn" {
  value = aws_sfn_state_machine.document.arn
}

output "function_arns" {
  value = { for k, f in module.fn : k => f.arn }
}
