# Disaster Recovery Validation

Status: **procedure only** - these checks have not been executed against a deployed environment. Record evidence (date, environment, result) when you run them.

| # | Check | Expected |
|---|---|---|
| 1 | Restore an overwritten object from S3 versions | Recovered |
| 2 | Restore a DynamoDB table (PITR) to a new table | Data present |
| 3 | AWS Backup restore test | Recovered |
| 4 | Replication (if enabled) | Objects appear in eu-west-1 within target |
| 5 | Redeploy stack in DR region from code | Succeeds with LZ DR outputs |
| 6 | Record achieved RTO/RPO | Documented (targets in docs/deployment-guide.md are unmeasured) |
