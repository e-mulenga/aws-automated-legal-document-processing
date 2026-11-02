# Cost and KMS Analysis (qualitative)

No dollar figures are claimed. Drivers: Textract pages (largest variable), OpenSearch (largest fixed, optional), Comprehend endpoint (fixed, optional), replication and versioning storage, KMS requests, Athena scans (10 GiB cutoff).

**Encryption by environment:** Development and Test environments use AWS-managed encryption keys to reduce AWS KMS operational costs and management overhead while maintaining encryption at rest. Production environments use Customer Managed Keys (CMKs) to satisfy governance, auditability, compliance, separation-of-duties, and enterprise security requirements.

Controls: S3 Bucket Keys, lifecycle tiering, on-demand DynamoDB, budget alert (`monthly_budget_usd`, off by default), OpenSearch/Comprehend/replication disabled by default.
