# Security Architecture

## Trust boundaries

1. Internet user -> API Gateway (JWT, MFA, throttling). 2. Presigned POST -> intake bucket (size/type conditions; content untrusted). 3. Quarantine boundary: nothing leaves intake until validated and scanned. 4. Workload account -> Landing Zone (read-only remote state; no LZ resources modified).

## Controls (Implemented in IaC unless noted)

| Area | Control |
|---|---|
| Identity | Cognito admin-create-only, MFA, groups, immutable `custom:tenant_id` |
| Authorisation | Server-side tenant, case-membership and confidentiality-clearance checks (unit-tested); uploader cannot review own document |
| Network | Serverless by default; Lambdas in VPC only for OpenSearch VPC mode (Optional) |
| Data at rest | SSE-KMS on buckets/tables/queues; prod requires LZ CMKs (plan-time precondition); dev/test AWS-managed keys |
| Data in transit | TLS-only bucket and topic policies; OpenSearch TLS 1.2 |
| Malware | GuardDuty Malware Protection for S3, fail-closed |
| Least privilege | One IAM role per Lambda; Step Functions role limited to workflow functions and the review queue |
| Logging | Structured allow-list only; Step Functions execution data excluded; no document content, filenames or party names in logs/metrics/alerts |
| Audit | Append-only JSON events to the audit bucket (no-delete bucket policy; optional Object Lock) queried through Athena |
| Secrets | Secrets Manager container; no values in Terraform/state; no secrets in env vars |
| Terraform outputs | No KMS ARNs, emails or secrets in outputs |
| Detective (LZ) | CloudTrail, Config, Security Hub, GuardDuty detector are Landing Zone-owned (assumption) |

## Known gaps / residual risk

* HTTP API cannot use AWS WAF.
* Presigned URLs are bearer tokens until they expire (default upload 300 s, download 120 s).
* Macie and automated redaction are Future.
* Application-level authorisation is the primary control for search; OpenSearch fine-grained access control is not used.
* See `docs/threat-model.md`.
