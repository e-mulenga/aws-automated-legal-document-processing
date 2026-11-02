# Non-sensitive identifiers only. No KMS ARNs, secrets, emails or document data.

output "api_endpoint" {
  description = "HTTPS endpoint for upload, review, search and legal-hold APIs."
  value       = module.document_ingestion.api_endpoint
}

output "user_pool_id" {
  value = module.document_ingestion.user_pool_id
}

output "user_pool_client_id" {
  value = module.document_ingestion.user_pool_client_id
}

output "state_machine_arn" {
  value = module.workflow.state_machine_arn
}

output "intake_bucket_name" {
  value = local.bucket_names["intake"]
}

output "audit_bucket_name" {
  value = local.bucket_names["audit"]
}

output "athena_workgroup" {
  value = module.search.athena_workgroup
}

output "landing_zone_contract_version" {
  value = local.landing_zone_contract_version
}

output "key_strategy" {
  value = local.key_strategy
}
