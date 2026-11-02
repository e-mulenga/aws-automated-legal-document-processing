# Architecture Overview

> Status key: **Implemented (IaC)** = written in Terraform in this repo, not deployed by the author; **Optional** = behind a flag; **Consumed** = provided by the Landing Zone; **Future** = not implemented.

## Boundaries

| Concern | Owner |
|---|---|
| Regional VPCs/subnets, organization metadata, encryption strategy and shared KMS map, central CloudTrail/Config/GuardDuty/access-log buckets | **Landing Zone** (consumed via `terraform_remote_state`) |
| Workload buckets, queues, workflow, Textract/classification, metadata store, search, human review, workload monitoring, backup | **This repository** |

Nothing in this repository creates a VPC, subnet, KMS key, organization resource or central log bucket.

## Logical architecture

1. **Ingest** - Cognito-authenticated API issues a size-limited presigned POST into the intake bucket (`document-ingestion`).
2. **Buffer** - S3 emits Object Created to EventBridge; a rule delivers to an SQS ingest queue with a DLQ.
3. **Orchestrate** - `ingest_trigger` starts one Step Functions Standard execution per document (deterministic execution name).
4. **Validate and scan** - type/size/magic-byte/encrypted-PDF checks, then GuardDuty Malware Protection for S3. Anything not clean goes to quarantine and raises a security alert.
5. **Register** - SHA-256 duplicate and version detection, then promotion to the validated bucket.
6. **Extract** - Textract asynchronous analysis with SNS completion and a Step Functions task token.
7. **Classify and validate** - rules (optional Comprehend), metadata validation, human review on any risk reason.
8. **Associate, index, finalise** - case association, optional OpenSearch indexing, final status, domain event, optional legal-hold copy.
9. **Operate** - CloudWatch alarms/dashboard, audit JSON in S3, Athena queries, AWS Backup.

## Document state model

`UPLOAD_PENDING -> RECEIVED -> VALIDATING -> REGISTERED -> EXTRACTING -> CLASSIFYING -> (REVIEW_REQUIRED -> IN_REVIEW) -> INDEXING -> COMPLETED`
Terminal/side states: `QUARANTINED`, `DUPLICATE`, `REJECTED`, `FAILED`.

## Synchronous vs asynchronous

Synchronous: upload URL issuance, download URL issuance, search, review API calls. Asynchronous: everything from S3 event onward (SQS, Step Functions, Textract callback, review wait).

## Retry and dead-letter paths

SQS DLQs for ingest, review and events; Lambda retries inside Step Functions for service errors; `HandleFailure` copies the object to the failed bucket and alerts; review timeout (default 72 h) fails the workflow rather than leaving it open forever.

## Regions and availability zones

Primary: af-south-1 (managed services span AZs). DR: eu-west-1 (optional replication and backup copy). Textract runs in `textract_region` (default eu-west-1) because availability in af-south-1 is unverified; this is cross-border processing and is gated by `data_residency_cross_region_processing_approved`.

## Diagrams

See `architecture/diagrams/` (PNG), `architecture/drawio/` and `architecture/mermaid/`. Diagrams show the intended design.
