# Runbook: Search Index Failure

Applies to a deployed environment. Do not paste document content or client names into tickets or chat.

1. Documents with `index_status = PENDING` or OpenSearch red alarm.
2. Check domain health, storage and access policy (search role ARNs).
3. In VPC mode confirm Landing Zone NAT/endpoints exist.
4. Re-index by re-invoking `index_document` with the document_id after recovery.
5. Metadata search via DynamoDB continues to work meanwhile.
