# Landing Zone Dependencies and Gaps

| Consumed output | Used for |
|---|---|
| `af_south_1` / `eu_west_1` (vpc, subnets, db subnet groups, azs) | Only OpenSearch VPC mode / VPC Lambdas (Optional) |
| `log_buckets.{cloudtrail,config,guardduty,access_logs}` | Documented delivery prefixes; access logging gated by region match |
| `organization_id/arn` | Exposed to locals for policy conditions (reserved) |
| `key_strategy`, `shared_kms_keys`, `kms_key_arns` | Encryption strategy per environment |
| `bedrock_*` (optional) | Bedrock guardrail/model policy wiring |
| `contract_schema_version` | Contract guard (expects "2") |
