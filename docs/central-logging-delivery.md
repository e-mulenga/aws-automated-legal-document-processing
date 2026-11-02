# Central Logging Delivery Requirements

This repository **does not create** central log buckets and **does not store legal documents** in them. Before enabling any delivery into an existing Landing Zone bucket, the Landing Zone owner must confirm:

| Item | Requirement |
|---|---|
| Bucket policy | Allow the delivering service principal (e.g. `delivery.logs.amazonaws.com`, `cloudtrail.amazonaws.com`, `config.amazonaws.com`, `logging.s3.amazonaws.com`) `s3:PutObject` to the prefix |
| Conditions | `aws:SourceAccount` = workload account; `aws:SourceArn` = the delivering resource ARN; `s3:x-amz-acl = bucket-owner-full-control` where ACLs apply |
| Encryption | Bucket default encryption key must allow the delivering principal (KMS grant/policy) |
| Ownership | BucketOwnerEnforced / bucket-owner-full-control |
| Region | Same region as the source for S3 server access logs (LZ bucket is us-east-1; workload is af-south-1 => not enabled) |
| Retention | Owned by the Landing Zone; this repo defines no lifecycle on central buckets |
| Prefixes (proposed) | `document-processing/cloudtrail/`, `document-processing/config/`, `document-processing/guardduty/`, `document-processing/access-logs/`, `document-processing/application/`, `document-processing/security-findings/`, `document-processing/audit-reports/` |

No document content, filenames or client information may be delivered to these prefixes. Application audit events stay in this workload's audit bucket.
