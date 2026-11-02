# Security Validation

Status: **procedure only** - these checks have not been executed against a deployed environment. Record evidence (date, environment, result) when you run them.

| # | Check | Expected |
|---|---|---|
| 1 | Check bucket policies | TLS-only; no public access |
| 2 | Check IAM roles | One role per Lambda; no wildcard resources except documented |
| 3 | Terraform outputs | No KMS ARNs/emails/secrets |
| 4 | Grep logs for content | None |
| 5 | Presigned URL expiry | Upload 300 s / download 120 s |
| 6 | EICAR test file (approved test only) | Quarantined + security alert |
| 7 | Audit bucket delete attempt | Denied |
