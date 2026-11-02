# Service Selection Rationale

Each service follows the same 15-point template. The **Status** line says whether the service is implemented in this repository's Terraform, optional behind a flag, consumed from the Landing Zone, or future work. Nothing here claims a deployed environment.


### Amazon S3

**Status:** Implemented in Terraform (modules/document-storage)

1. **Why It Was Selected:** Durable, versioned, encrypted object storage with per-stage buckets and lifecycle control.
2. **Problem It Solves:** Stores uploaded, validated, processed, quarantined, failed, held and exported documents and audit evidence.
3. **Alternatives Considered:** EFS, FSx, DynamoDB (400 KB item limit), third-party DMS.
4. **Why It Was Preferred:** Eleven-nines durability, versioning, Block Public Access, bucket policies, optional Object Lock and replication, native EventBridge events.
5. **Security Benefits:** Bucket-level TLS-only policy, BPA, BucketOwnerEnforced, SSE-KMS, no-delete policy on audit/legal-hold, presigned URLs short-lived.
6. **Reliability Benefits:** Versioning protects against overwrite/delete; optional cross-region replication (CRR + RTC) for DR.
7. **Scalability Benefits:** Effectively unlimited objects and request rates; stage-per-bucket isolates lifecycle rules.
8. **Performance Benefits:** Large objects handled via presigned POST and range reads; Textract reads from S3 directly.
9. **Operational Benefits:** Lifecycle rules, bucket policy and tags are declarative; EventBridge notifications remove polling.
10. **Cost Considerations:** Pay per GB and request; lifecycle to IA/Glacier; versioning and replication multiply storage; S3 Bucket Keys reduce KMS calls.
11. **Technical Use Case:** Intake -> validated -> processed pipeline with checksum-based registration.
12. **DocuLaw Business Use Case:** Single filing system for matter documents with controlled retention.
13. **Enterprise Legal Use Case:** Immutable-style audit evidence and legal-hold copies with optional Object Lock (retention is a legal decision).
14. **AWS Well-Architected Alignment:** Security, Reliability, Cost Optimization, Sustainability (lifecycle tiering).
15. **Risks and Limitations:** Object Lock COMPLIANCE cannot be undone; access-logging needs a same-region target (the Landing Zone log bucket is in another region, so it is off by default).


### Amazon Textract

**Status:** Implemented in Terraform (modules/textract); region gated by data-residency approval

1. **Why It Was Selected:** Managed OCR with forms, tables and signature detection; asynchronous API suits multi-page PDFs.
2. **Problem It Solves:** Turns scanned/digital legal documents into text, key-value pairs and tables without running OCR fleets.
3. **Alternatives Considered:** Tesseract on ECS/Lambda, commercial OCR SaaS, Bedrock multimodal models.
4. **Why It Was Preferred:** Native AWS integration (SNS completion, S3 output), IAM-governed, no model hosting.
5. **Security Benefits:** Data stays within AWS; access only through scoped IAM; staging bucket is encrypted with 1-day expiry.
6. **Reliability Benefits:** Async jobs + SNS callback + task token decouple from Lambda timeouts; ClientRequestToken makes starts idempotent.
7. **Scalability Benefits:** Scales with job concurrency quotas; Step Functions waits cost nothing.
8. **Performance Benefits:** Async API handles large multi-page documents; accuracy is document-dependent and unmeasured here.
9. **Operational Benefits:** No servers; JobTag and tokens make failures traceable without logging content.
10. **Cost Considerations:** Per-page pricing by feature (TABLES/FORMS/SIGNATURES cost more); feature list is a variable.
11. **Technical Use Case:** StartDocumentAnalysis with SNS NotificationChannel and OutputConfig to staging.
12. **DocuLaw Business Use Case:** Faster intake of scanned pleadings, contracts and correspondence.
13. **Enterprise Legal Use Case:** Searchable text for matter documents; low-confidence output is routed to a human, never trusted blindly.
14. **AWS Well-Architected Alignment:** Operational Excellence, Reliability, Performance Efficiency.
15. **Risks and Limitations:** Availability in af-south-1 is UNVERIFIED (assumed to need a cross-region call); the S3 object must be in the Textract region, so cross-border processing requires explicit legal/privacy approval. Accuracy is not claimed.


### Amazon Comprehend

**Status:** Optional (flag enable_comprehend, needs a custom classifier endpoint)

1. **Why It Was Selected:** Managed NLP for custom document classification when rules are insufficient.
2. **Problem It Solves:** Improves classification where keyword rules score low.
3. **Alternatives Considered:** Rules only, SageMaker, Bedrock.
4. **Why It Was Preferred:** Managed training/inference; plugs in as a fallback after rules.
5. **Security Benefits:** Scoped IAM on the endpoint ARN; only low-score documents are sent (first 4,500 chars).
6. **Reliability Benefits:** Falls back to rules if the call fails.
7. **Scalability Benefits:** Endpoint throughput units scale inference.
8. **Performance Benefits:** Real-time endpoint latency is predictable.
9. **Operational Benefits:** No model hosting to patch.
10. **Cost Considerations:** Custom endpoints bill hourly even when idle; therefore off by default.
11. **Technical Use Case:** classify_document calls ClassifyDocument when the rule score is below threshold.
12. **DocuLaw Business Use Case:** Better typing of non-standard documents.
13. **Enterprise Legal Use Case:** Classifier must be trained on authorised, labelled data; outputs remain advisory.
14. **AWS Well-Architected Alignment:** Performance Efficiency, Cost Optimization (flag).
15. **Risks and Limitations:** Idle endpoint cost, training-data governance, regional availability unverified, accuracy not measured.


### Amazon Bedrock

**Status:** Optional / future-leaning (flag enable_bedrock; handler does not call Bedrock yet)

1. **Why It Was Selected:** Foundation models for advanced extraction/summarisation, constrained by Landing Zone guardrails.
2. **Problem It Solves:** Handles unstructured edge cases beyond rules.
3. **Alternatives Considered:** Comprehend, SageMaker, self-hosted LLMs.
4. **Why It Was Preferred:** Uses LZ approved-models policy and guardrail; no model infrastructure.
5. **Security Benefits:** Guardrails; IAM attachment of the LZ approved-models policy; no training on customer data by default.
6. **Reliability Benefits:** Managed service SLAs; failure falls back to human review.
7. **Scalability Benefits:** On-demand throughput.
8. **Performance Benefits:** Latency higher than rules.
9. **Operational Benefits:** Central guardrail governance in the LZ.
10. **Cost Considerations:** Token-based cost; disabled by default.
11. **Technical Use Case:** Reserved IAM wiring and env vars (model id, guardrail) are in place; invocation code is a documented future enhancement.
12. **DocuLaw Business Use Case:** Possible summarisation of long documents for reviewers.
13. **Enterprise Legal Use Case:** Any generative output about legal content is advisory and must be reviewed by a legal professional.
14. **AWS Well-Architected Alignment:** Security, Operational Excellence.
15. **Risks and Limitations:** Hallucination risk, prompt-injection via document text, residency of inference, cost. Marked FUTURE: not invoked by the current Lambda code.


### AWS Step Functions

**Status:** Implemented in Terraform (modules/workflow)

1. **Why It Was Selected:** Durable orchestration with callbacks (waitForTaskToken), retries and catch paths.
2. **Problem It Solves:** Coordinates a long, branching, human-in-the-loop workflow without custom state code.
3. **Alternatives Considered:** SQS + chained Lambdas, Airflow, SWF.
4. **Why It Was Preferred:** Visual state, built-in retry/catch, task-token callbacks for Textract and review.
5. **Security Benefits:** Execution data logging is disabled (include_execution_data = false) so content is not logged; scoped execution role.
6. **Reliability Benefits:** State is durable across failures; deterministic execution names prevent duplicate runs.
7. **Scalability Benefits:** Standard workflows scale to long-running parallel executions.
8. **Performance Benefits:** Orchestration overhead is small relative to OCR time.
9. **Operational Benefits:** Execution history and X-Ray tracing aid support.
10. **Cost Considerations:** Standard workflows bill per state transition; idle waits are free.
11. **Technical Use Case:** ValidateFile -> scan -> register -> extract -> classify -> review -> index -> finalize.
12. **DocuLaw Business Use Case:** Every document follows the same auditable path.
13. **Enterprise Legal Use Case:** Defensible, repeatable intake process with explicit human-review gate.
14. **AWS Well-Architected Alignment:** Reliability, Operational Excellence.
15. **Risks and Limitations:** 256 KB payload limit (results kept as references), review timeout fails the workflow by design (documented).


### AWS Lambda

**Status:** Implemented in Terraform (modules/lambda-function plus stage modules)

1. **Why It Was Selected:** Event-driven compute for small, single-purpose steps.
2. **Problem It Solves:** Runs validation, registration, classification, review and search logic.
3. **Alternatives Considered:** ECS/Fargate, EC2, Glue.
4. **Why It Was Preferred:** Zero idle cost, per-function IAM, native integrations.
5. **Security Benefits:** One IAM role per function; no secrets in env vars; JSON logs with an allow-list of fields.
6. **Reliability Benefits:** Retries via Step Functions/SQS; DLQ on queue triggers.
7. **Scalability Benefits:** Concurrency scales automatically; SQS mapping max concurrency caps downstream load.
8. **Performance Benefits:** arm64 Graviton and shared package; large files are streamed in chunks.
9. **Operational Benefits:** Uniform logging and metrics helpers; X-Ray optional.
10. **Cost Considerations:** Pay per ms; arm64 is cheaper; long OCR waits do not consume Lambda time.
11. **Technical Use Case:** Python 3.12 handlers in lambda/src with unit-tested pure logic.
12. **DocuLaw Business Use Case:** Automation of repetitive filing steps.
13. **Enterprise Legal Use Case:** Least-privilege automation that leaves an audit trail.
14. **AWS Well-Architected Alignment:** Cost Optimization, Sustainability, Security.
15. **Risks and Limitations:** 15-minute limit, package size, cold starts; VPC placement (search only) requires LZ NAT/endpoints.


### Amazon EventBridge

**Status:** Implemented in Terraform (modules/eventbridge)

1. **Why It Was Selected:** Event bus for S3 events, security findings, workflow failures and domain events.
2. **Problem It Solves:** Decouples S3 uploads from processing and routes operational events.
3. **Alternatives Considered:** Direct S3 -> Lambda, S3 -> SQS notifications.
4. **Why It Was Preferred:** Rule-level filtering, retries, DLQ, optional archive/replay.
5. **Security Benefits:** Resource-based policies; events carry identifiers only.
6. **Reliability Benefits:** Retry with backoff and DLQ on targets.
7. **Scalability Benefits:** High default throughput.
8. **Performance Benefits:** Near-real-time delivery.
9. **Operational Benefits:** Central routing table in Terraform.
10. **Cost Considerations:** Per-event pricing; archive optional.
11. **Technical Use Case:** S3 Object Created -> SQS ingest queue; GuardDuty result -> security topic.
12. **DocuLaw Business Use Case:** Reliable intake trigger.
13. **Enterprise Legal Use Case:** Traceable domain events (Document.Completed) for downstream systems.
14. **AWS Well-Architected Alignment:** Reliability, Operational Excellence.
15. **Risks and Limitations:** At-least-once delivery: consumers must be idempotent (they are).


### Amazon SQS

**Status:** Implemented in Terraform (modules/sqs)

1. **Why It Was Selected:** Durable buffer with dead-letter queues between S3 events, workflow starts and review tasks.
2. **Problem It Solves:** Absorbs upload bursts and failures.
3. **Alternatives Considered:** Direct Lambda invocation, Kinesis.
4. **Why It Was Preferred:** Simple, durable, supports partial batch failure and redrive.
5. **Security Benefits:** Queue policies scoped to EventBridge rule ARN; SSE (SQS-managed or CMK).
6. **Reliability Benefits:** DLQs with alarms; redrive supported.
7. **Scalability Benefits:** Elastic throughput; max-concurrency caps protect Step Functions.
8. **Performance Benefits:** Batching reduces per-message overhead.
9. **Operational Benefits:** DLQ depth alarms drive runbooks.
10. **Cost Considerations:** Very low per-request cost.
11. **Technical Use Case:** ingest queue and review queue with their DLQs.
12. **DocuLaw Business Use Case:** Controlled start rate for workflows.
13. **Enterprise Legal Use Case:** No lost intake events during spikes or outages.
14. **AWS Well-Architected Alignment:** Reliability, Cost Optimization.
15. **Risks and Limitations:** Standard queues are at-least-once and unordered; duplicate starts are prevented by deterministic execution names.


### Amazon SNS

**Status:** Implemented in Terraform (modules/notifications; Textract topic in modules/textract)

1. **Why It Was Selected:** Fan-out notifications for alerts, security events and Textract completion.
2. **Problem It Solves:** Notifies operators and releases Textract task tokens.
3. **Alternatives Considered:** Email from Lambda, SES, Slack webhooks.
4. **Why It Was Preferred:** Native service principal integrations (CloudWatch, Budgets, EventBridge, Textract).
5. **Security Benefits:** TLS-only topic policy; subscriptions only for addresses supplied at apply time (never committed).
6. **Reliability Benefits:** Retries to subscribers.
7. **Scalability Benefits:** High fan-out.
8. **Performance Benefits:** Low latency.
9. **Operational Benefits:** Single alerts topic for alarms.
10. **Cost Considerations:** Negligible at this volume.
11. **Technical Use Case:** Alert, security and event topics; AmazonTextract-* completion topic.
12. **DocuLaw Business Use Case:** Operations awareness of failures and quarantines.
13. **Enterprise Legal Use Case:** Prompt notification of suspected malware or review backlog.
14. **AWS Well-Architected Alignment:** Operational Excellence, Security.
15. **Risks and Limitations:** AWS-managed SNS key breaks EventBridge/CloudWatch publishing, so dev topics are intentionally unencrypted at the topic level and carry no document content.


### Amazon DynamoDB

**Status:** Implemented in Terraform (modules/metadata-store)

1. **Why It Was Selected:** Key-value/document store for metadata, idempotency, cases and review tasks.
2. **Problem It Solves:** Fast authoritative lookups by document, case, client, checksum, status and job id.
3. **Alternatives Considered:** RDS/Aurora, OpenSearch as primary store.
4. **Why It Was Preferred:** Serverless, single-digit-ms reads, PITR, TTL, conditional writes.
5. **Security Benefits:** Encryption at rest (CMK when LZ provides), IAM per table/index, deletion protection in prod.
6. **Reliability Benefits:** PITR and AWS Backup; multi-AZ by design.
7. **Scalability Benefits:** On-demand capacity scales with load.
8. **Performance Benefits:** GSIs give predictable access paths.
9. **Operational Benefits:** No patching; PITR simplifies recovery.
10. **Cost Considerations:** On-demand billing suits spiky workloads; GSIs add write cost.
11. **Technical Use Case:** documents, idempotency (TTL), cases, review_tasks tables.
12. **DocuLaw Business Use Case:** Case association and status tracking.
13. **Enterprise Legal Use Case:** Authoritative record for chain of processing; authorisation attributes (tenant, case, confidentiality).
14. **AWS Well-Architected Alignment:** Reliability, Performance Efficiency, Cost Optimization.
15. **Risks and Limitations:** Not a full-text engine; Scan avoided by design; 400 KB item limit means extracted text lives in S3.


### Amazon OpenSearch Service

**Status:** Optional (flag enable_opensearch)

1. **Why It Was Selected:** Full-text search, highlighting and facets over extracted text.
2. **Problem It Solves:** Finds documents by content across authorised cases.
3. **Alternatives Considered:** DynamoDB-only search, Athena, Kendra.
4. **Why It Was Preferred:** Mature search engine with fine-grained queries.
5. **Security Benefits:** Encrypted at rest and in transit, VPC mode option, IAM-only access policy; authorisation filters are always inside the query.
6. **Reliability Benefits:** Two-node zone-aware cluster when instance_count > 1.
7. **Scalability Benefits:** Scale by instance type/count.
8. **Performance Benefits:** Inverted index for fast text queries.
9. **Operational Benefits:** Managed upgrades and snapshots.
10. **Cost Considerations:** Always-on cluster cost: the largest fixed cost; disabled by default in dev.
11. **Technical Use Case:** index_document and search_api with mandatory tenant, clearance and case filters.
12. **DocuLaw Business Use Case:** Fast document retrieval for case teams.
13. **Enterprise Legal Use Case:** Search without exposing privileged material to unauthorised users.
14. **AWS Well-Architected Alignment:** Performance Efficiency, Security.
15. **Risks and Limitations:** VPC mode needs LZ NAT/endpoints (none exported); document-level security is enforced by the API, not by OpenSearch; the index holds full text and must be treated as confidential data.


### Amazon Athena

**Status:** Implemented in Terraform (modules/search: workgroup, named queries)

1. **Why It Was Selected:** Serverless SQL over audit JSON.
2. **Problem It Solves:** Answers who/what/when audit questions.
3. **Alternatives Considered:** OpenSearch, CloudWatch Logs Insights.
4. **Why It Was Preferred:** No cluster; partition projection avoids crawlers.
5. **Security Benefits:** Workgroup enforces encrypted results and a scan cutoff.
6. **Reliability Benefits:** Serverless.
7. **Scalability Benefits:** Scales with data.
8. **Performance Benefits:** Partition projection prunes by date.
9. **Operational Benefits:** Named queries kept in queries/.
10. **Cost Considerations:** Pay per TB scanned; 10 GiB cutoff per query.
11. **Technical Use Case:** Queries over audit_events by dt partition.
12. **DocuLaw Business Use Case:** Records managers can review activity.
13. **Enterprise Legal Use Case:** Evidence for access reviews.
14. **AWS Well-Architected Alignment:** Cost Optimization, Operational Excellence.
15. **Risks and Limitations:** Audit completeness depends on application writes; CloudTrail data events are Landing Zone-owned.


### AWS Glue

**Status:** Implemented in Terraform (modules/search: Data Catalog table only)

1. **Why It Was Selected:** Data Catalog definition for the audit table.
2. **Problem It Solves:** Gives Athena a schema.
3. **Alternatives Considered:** Hive DDL in Athena only.
4. **Why It Was Preferred:** Declarative table with partition projection, no crawler.
5. **Security Benefits:** No data movement.
6. **Reliability Benefits:** Managed catalog.
7. **Scalability Benefits:** Scales with partitions.
8. **Performance Benefits:** Projection avoids partition listing.
9. **Operational Benefits:** Schema in code.
10. **Cost Considerations:** Catalog is free at this scale.
11. **Technical Use Case:** audit_events external table.
12. **DocuLaw Business Use Case:** Queryable audit trail.
13. **Enterprise Legal Use Case:** Supports legal-hold and access reviews.
14. **AWS Well-Architected Alignment:** Operational Excellence.
15. **Risks and Limitations:** Schema evolution is manual.


### Amazon API Gateway

**Status:** Implemented in Terraform (modules/document-ingestion)

1. **Why It Was Selected:** HTTP API with JWT authorizer in front of Lambda.
2. **Problem It Solves:** Authenticated API for upload, download, review, search, legal hold.
3. **Alternatives Considered:** ALB + Lambda, REST API.
4. **Why It Was Preferred:** Cheaper and simpler than REST APIs; native JWT authorizer.
5. **Security Benefits:** JWT validation, throttling, metadata-only access logs.
6. **Reliability Benefits:** Regional managed service.
7. **Scalability Benefits:** Automatic scaling.
8. **Performance Benefits:** Low latency.
9. **Operational Benefits:** Stage throttling and access logs.
10. **Cost Considerations:** Per-request pricing.
11. **Technical Use Case:** POST /uploads, /search, review and download routes.
12. **DocuLaw Business Use Case:** Controlled entry point for staff.
13. **Enterprise Legal Use Case:** No unauthenticated access to legal documents.
14. **AWS Well-Architected Alignment:** Security, Performance Efficiency.
15. **Risks and Limitations:** HTTP APIs do not support AWS WAF; documented risk. Front with CloudFront+WAF or move to REST API if WAF is mandated.


### Amazon Cognito

**Status:** Implemented in Terraform (modules/document-ingestion)

1. **Why It Was Selected:** User pool with MFA, groups and immutable tenant claim.
2. **Problem It Solves:** Authenticates staff and carries role and tenant claims.
3. **Alternatives Considered:** Federated IdP only, custom auth.
4. **Why It Was Preferred:** Managed identity with groups and JWTs.
5. **Security Benefits:** Admin-create-only users, 14-char policy, MFA, immutable custom:tenant_id.
6. **Reliability Benefits:** Managed service.
7. **Scalability Benefits:** Scales to many users.
8. **Performance Benefits:** Token validation at the gateway.
9. **Operational Benefits:** Groups map to authorisation roles.
10. **Cost Considerations:** Free tier then per-MAU.
11. **Technical Use Case:** Groups: attorney, paralegal, reviewer, records-manager, admin.
12. **DocuLaw Business Use Case:** Staff sign-in.
13. **Enterprise Legal Use Case:** Basis for tenant isolation and clearance.
14. **AWS Well-Architected Alignment:** Security.
15. **Risks and Limitations:** Production should federate with the firm IdP (future); group-to-clearance mapping must be governed.


### AWS IAM

**Status:** Implemented in Terraform (modules/iam)

1. **Why It Was Selected:** Least-privilege roles per function and for Step Functions.
2. **Problem It Solves:** Limits blast radius of each handler.
3. **Alternatives Considered:** Shared roles.
4. **Why It Was Preferred:** Fine-grained per-function policies.
5. **Security Benefits:** One role per Lambda; scoped resources; source-account condition on trust.
6. **Reliability Benefits:** Not applicable.
7. **Scalability Benefits:** Scales with roles.
8. **Performance Benefits:** No impact.
9. **Operational Benefits:** Policies are reviewable in one map.
10. **Cost Considerations:** No cost.
11. **Technical Use Case:** validate_upload may read intake only, etc.
12. **DocuLaw Business Use Case:** Prevents cross-function data access.
13. **Enterprise Legal Use Case:** Supports separation of duties.
14. **AWS Well-Architected Alignment:** Security.
15. **Risks and Limitations:** Some actions require Resource '*' (Textract, X-Ray, SendTaskSuccess); documented.


### AWS KMS

**Status:** Consumed from the Landing Zone (this repo never creates keys)

1. **Why It Was Selected:** Encryption keys governed by the LZ key strategy.
2. **Problem It Solves:** Encryption at rest with the right key class per environment.
3. **Alternatives Considered:** Per-repo keys.
4. **Why It Was Preferred:** Central key governance.
5. **Security Benefits:** Prod uses Customer Managed Keys; dev/test use AWS-managed keys.
6. **Reliability Benefits:** Replica keys needed for DR (precondition checked).
7. **Scalability Benefits:** Managed.
8. **Performance Benefits:** S3 Bucket Keys reduce calls.
9. **Operational Benefits:** Key policy managed in LZ.
10. **Cost Considerations:** Dev/Test use AWS-managed encryption keys to avoid CMK cost; prod uses CMKs for governance.
11. **Technical Use Case:** Mapped by var.kms_key_domains.
12. **DocuLaw Business Use Case:** Protects confidential client data.
13. **Enterprise Legal Use Case:** Auditability and separation of duties.
14. **AWS Well-Architected Alignment:** Security, Cost Optimization.
15. **Risks and Limitations:** Current LZ exports null shared keys with aws-managed strategy: stage/prod plans fail until the LZ exports CMK ARNs.


### AWS Secrets Manager

**Status:** Implemented in Terraform (modules/security): container only

1. **Why It Was Selected:** Holds future integration credentials.
2. **Problem It Solves:** Avoids secrets in code or environment variables.
3. **Alternatives Considered:** SSM SecureString, env vars.
4. **Why It Was Preferred:** Rotation support, KMS encryption.
5. **Security Benefits:** No secret value in Terraform state.
6. **Reliability Benefits:** Regional replication optional.
7. **Scalability Benefits:** Managed.
8. **Performance Benefits:** Not on the hot path.
9. **Operational Benefits:** Out-of-band value management.
10. **Cost Considerations:** Per-secret monthly cost.
11. **Technical Use Case:** Placeholder for e-signature/case-system credentials.
12. **DocuLaw Business Use Case:** Future integrations.
13. **Enterprise Legal Use Case:** Credential hygiene.
14. **AWS Well-Architected Alignment:** Security.
15. **Risks and Limitations:** Empty until an integration exists.


### Amazon CloudWatch

**Status:** Implemented in Terraform (modules/monitoring)

1. **Why It Was Selected:** Logs, metrics, alarms and dashboard.
2. **Problem It Solves:** Detects failures, backlog and abuse signals.
3. **Alternatives Considered:** Third-party APM.
4. **Why It Was Preferred:** Native for all services; EMF metrics.
5. **Security Benefits:** Logs restricted to an allow-list; no content.
6. **Reliability Benefits:** Alarms on DLQs, failures, 5xx.
7. **Scalability Benefits:** Scales.
8. **Performance Benefits:** Near-real-time.
9. **Operational Benefits:** One dashboard, alarms to alerts topic.
10. **Cost Considerations:** Per-metric/alarm/log GB; retention is a variable.
11. **Technical Use Case:** ExecutionsFailed, DLQ depth, age, review backlog, quarantines.
12. **DocuLaw Business Use Case:** Operations visibility.
13. **Enterprise Legal Use Case:** Evidence of monitoring.
14. **AWS Well-Architected Alignment:** Operational Excellence, Reliability.
15. **Risks and Limitations:** Alarm thresholds are starting points, not tuned.


### AWS X-Ray

**Status:** Optional (flag enable_xray)

1. **Why It Was Selected:** Distributed tracing.
2. **Problem It Solves:** Finds latency across Lambda/Step Functions.
3. **Alternatives Considered:** OpenTelemetry collector.
4. **Why It Was Preferred:** Native.
5. **Security Benefits:** Trace data holds no content.
6. **Reliability Benefits:** Not applicable.
7. **Scalability Benefits:** Sampling.
8. **Performance Benefits:** Pinpoints slow steps.
9. **Operational Benefits:** Service map.
10. **Cost Considerations:** Per-trace cost.
11. **Technical Use Case:** Active tracing on Lambda and state machine.
12. **DocuLaw Business Use Case:** Troubleshooting.
13. **Enterprise Legal Use Case:** Faster incident resolution.
14. **AWS Well-Architected Alignment:** Operational Excellence.
15. **Risks and Limitations:** Sampling hides rare faults.


### Amazon GuardDuty

**Status:** Malware Protection for S3 plan implemented (modules/malware-scanning); detector owned by LZ

1. **Why It Was Selected:** Malware scanning of uploaded objects.
2. **Problem It Solves:** Stops malicious files entering the workflow.
3. **Alternatives Considered:** ClamAV Lambda/ECS.
4. **Why It Was Preferred:** Managed engine, native tagging.
5. **Security Benefits:** Objects are quarantined on THREATS_FOUND or any non-clean result (fail closed).
6. **Reliability Benefits:** Timeouts treated as unscanned -> quarantine.
7. **Scalability Benefits:** Scales with uploads.
8. **Performance Benefits:** Scan latency is bounded by MALWARE_SCAN_MAX_ATTEMPTS.
9. **Operational Benefits:** Findings route via EventBridge to the security topic.
10. **Cost Considerations:** Per-GB scanned.
11. **Technical Use Case:** Tag GuardDutyMalwareScanStatus read by check_scan_status.
12. **DocuLaw Business Use Case:** Protects staff from infected filings.
13. **Enterprise Legal Use Case:** Reduces risk of malware in the records system.
14. **AWS Well-Architected Alignment:** Security.
15. **Risks and Limitations:** Regional availability must be verified; scanning size limits apply; disabled scanning is permitted only outside prod.


### AWS Security Hub

**Status:** Consumed from the Landing Zone (assumed; not created here)

1. **Why It Was Selected:** Aggregated findings.
2. **Problem It Solves:** Central security posture.
3. **Alternatives Considered:** Custom dashboards.
4. **Why It Was Preferred:** Org-wide aggregation.
5. **Security Benefits:** Detective control.
6. **Reliability Benefits:** Managed.
7. **Scalability Benefits:** Org scale.
8. **Performance Benefits:** N/A.
9. **Operational Benefits:** Single pane.
10. **Cost Considerations:** Per finding/check.
11. **Technical Use Case:** Receives findings from workload services.
12. **DocuLaw Business Use Case:** Security oversight.
13. **Enterprise Legal Use Case:** Evidence for reviews.
14. **AWS Well-Architected Alignment:** Security.
15. **Risks and Limitations:** Not verified in the LZ outputs; treated as an assumption.


### AWS CloudTrail

**Status:** Consumed from the Landing Zone (central bucket output); not created here

1. **Why It Was Selected:** Account activity logging.
2. **Problem It Solves:** API audit trail.
3. **Alternatives Considered:** Custom logging.
4. **Why It Was Preferred:** Org trail in central bucket.
5. **Security Benefits:** Tamper-evident audit.
6. **Reliability Benefits:** Durable.
7. **Scalability Benefits:** Org scale.
8. **Performance Benefits:** N/A.
9. **Operational Benefits:** Central.
10. **Cost Considerations:** Data events cost extra.
11. **Technical Use Case:** S3/KMS API history.
12. **DocuLaw Business Use Case:** Accountability.
13. **Enterprise Legal Use Case:** Complements application audit events.
14. **AWS Well-Architected Alignment:** Security.
15. **Risks and Limitations:** S3 data events for workload buckets are an LZ decision; prefixes for this repo are documented in docs/central-logging-delivery.md.


### AWS Config

**Status:** Consumed from the Landing Zone (central bucket output); not created here

1. **Why It Was Selected:** Configuration compliance.
2. **Problem It Solves:** Detects drift.
3. **Alternatives Considered:** Manual reviews.
4. **Why It Was Preferred:** Org-wide.
5. **Security Benefits:** Detective.
6. **Reliability Benefits:** Managed.
7. **Scalability Benefits:** Org scale.
8. **Performance Benefits:** N/A.
9. **Operational Benefits:** Central.
10. **Cost Considerations:** Per rule evaluation.
11. **Technical Use Case:** Checks bucket encryption/public access.
12. **DocuLaw Business Use Case:** Governance.
13. **Enterprise Legal Use Case:** Evidence for reviews.
14. **AWS Well-Architected Alignment:** Security, Operational Excellence.
15. **Risks and Limitations:** Rule set is LZ-owned


### AWS Backup

**Status:** Implemented in Terraform (modules/backup; flag enable_backup)

1. **Why It Was Selected:** Centralised backup of DynamoDB and S3.
2. **Problem It Solves:** Recovery from deletion/corruption.
3. **Alternatives Considered:** Custom scripts, only PITR/versioning.
4. **Why It Was Preferred:** Policy-based, vault with CMK, cross-region copy option.
5. **Security Benefits:** Vault encrypted with the backup key.
6. **Reliability Benefits:** Independent recovery point.
7. **Scalability Benefits:** Scales.
8. **Performance Benefits:** N/A.
9. **Operational Benefits:** One plan.
10. **Cost Considerations:** Storage cost; retention is a variable.
11. **Technical Use Case:** Daily plan for tables and key buckets.
12. **DocuLaw Business Use Case:** Records recovery.
13. **Enterprise Legal Use Case:** Distinct from versioning (object recovery), replication (DR copy) and legal hold (retention).
14. **AWS Well-Architected Alignment:** Reliability.
15. **Risks and Limitations:** Restores 


### Amazon Macie

**Status:** Future enhancement (not implemented)

1. **Why It Was Selected:** Sensitive-data discovery.
2. **Problem It Solves:** Would detect unexpected PII in buckets.
3. **Alternatives Considered:** Custom scanning.
4. **Why It Was Preferred:** Managed discovery.
5. **Security Benefits:** Detective.
6. **Reliability Benefits:** Managed.
7. **Scalability Benefits:** Scales.
8. **Performance Benefits:** N/A.
9. **Operational Benefits:** Findings to Security Hub.
10. **Cost Considerations:** Per-GB inspected; significant at volume.
11. **Technical Use Case:** Scan processed bucket.
12. **DocuLaw Business Use Case:** Reduce misfiled PII.
13. **Enterprise Legal Use Case:** Privilege and privacy assurance.
14. **AWS Well-Architected Alignment:** Security.
15. **Risks and Limitations:** Not implemented; legal documents are expected to contain sensitive data, so Macie would flag nearly everything without tuning.
