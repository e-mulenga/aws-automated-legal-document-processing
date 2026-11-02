# Ingestion Validation

Status: **procedure only** - these checks have not been executed against a deployed environment. Record evidence (date, environment, result) when you run them.

| # | Check | Expected |
|---|---|---|
| 1 | Upload a synthetic PDF with a valid token | 201, document_id, presigned POST |
| 2 | Upload with a disallowed extension | 400 |
| 3 | POST without token | 401 from API Gateway |
| 4 | Upload to a case in another tenant | 404 |
| 5 | Upload > MAX_UPLOAD_BYTES | S3 rejects (content-length-range) |
| 6 | Upload a renamed .exe as .pdf | Quarantined as UNSUPPORTED |
| 7 | Upload password-protected PDF | Quarantined as UNSUPPORTED |
| 8 | Replay with same Idempotency-Key | Same document_id |
| 9 | Re-deliver the S3 event | No second execution (ExecutionAlreadyExists handled) |
