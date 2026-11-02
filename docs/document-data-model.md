# Document Data Model

## documents (DynamoDB, PK `document_id`)
`tenant_id`, `case_id`, `client_id`, `processing_status`, `upload_timestamp`, `uploaded_by`, `original_filename`, `confidentiality`, `sha256`, `tenant_checksum` (`tenant#sha256`), `size_bytes`, `content_type`, `version`, `supersedes`, `duplicate_of`, `storage {bucket,key}`, `text_key`, `document_type`, `classification {...}`, `fields {...}`, `extraction {...}`, `review_reasons`, `review_id`, `legal_hold*`, `index_status`, `failure_code`, `task_token` (transient).
GSIs: `case_index`, `client_index`, `checksum_index`, `status_index`, `textract_job_index` (keys only).

## cases (PK `case_id`, GSI `tenant_index`)
`tenant_id`, `client_id`, `status` (OPEN/...), `default_confidentiality`, optional `members` (user subs), `legal_hold`.

## review_tasks (PK `review_id`, GSI `status_index` on `review_status`+`due_at`)
`document_id`, `tenant_id`, `reasons`, `review_status` (OPEN/IN_REVIEW/DECIDING/DECIDED/EXPIRED), `claimed_by`, `uploaded_by`, `due_epoch`, `task_token` (removed on decision, never returned by API).

## idempotency (PK `idempotency_key`, TTL `expires_at`)

## Audit event (S3 JSON lines, `audit/dt=YYYY-MM-DD/`)
`event_time, event_type, document_id, case_id, actor, correlation_id, status, detail` - identifiers and codes only.

## Confidentiality levels
STANDARD(0) < CONFIDENTIAL(1) < PRIVILEGED(2) < RESTRICTED(3). Group clearance (planned policy, configurable in code): paralegal/reviewer = 1, attorney/records-manager = 2, admin = 3.

## Seeding cases
Cases are created out of band (future case-management integration). Example: `aws dynamodb put-item --table-name <prefix>-cases --item '{"case_id":{"S":"CASE-001"},"tenant_id":{"S":"tenant-a"},"client_id":{"S":"CLIENT-001"},"status":{"S":"OPEN"}}'`.
