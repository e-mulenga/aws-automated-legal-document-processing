# AWS Automated Legal Document Processing (DocuLaw)

> **Portfolio architecture case study.** Infrastructure as Code and a reference implementation for intelligent document processing in a legal-technology setting. 
** Synthetic data only. Not legal advice.

**Capability labels used throughout:** *Implemented (IaC)* = written in this repo · *Optional* = behind a feature flag · *Consumed* = provided by the Landing Zone · *Future* = not implemented.

## 1. Project Title
AWS Automated Legal Document Processing - secure ingestion, extraction, classification, human review, search and audit on AWS, built with Terraform on top of an existing AWS Enterprise Landing Zone.

## 2. Executive Summary
A serverless pipeline accepts legal documents through an authenticated API, validates and malware-scans them, detects exact duplicates, extracts text with Amazon Textract (asynchronous), classifies with versioned rules (optional Comprehend), routes risky or low-confidence results to a human reviewer, associates documents with cases, indexes them for authorised search, and records an audit trail. Shared foundations (regional networking, organization metadata, encryption strategy, central log buckets) are **consumed** from the Landing Zone's Terraform remote state; this repository creates only workload resources.

## 3. Business Scenario

## Business Scenario

### Automated Document Processing

DocuLaw is a legal firm that processes thousands of legal documents daily.
Manual document intake, classification, metadata capture, and storage result in
processing delays, inconsistent filing, and operational errors.

Legal and administrative teams need a secure and scalable way to recognize
documents, extract relevant information, associate documents with the correct
case, retrieve documents quickly, and track each document throughout its
lifecycle.

### Pain Points

- Slow and error-prone manual workflows.
- High operational costs for document management.
- No easy way to retrieve documents for cases.
- Inconsistent document classification and metadata.
- Limited full-text search.
- Difficulty detecting duplicate uploads.
- Limited monitoring of processing failures.
- Weak auditability of document access and processing.
- Risk of exposing privileged or confidential information.
- Complex records-retention and legal-hold requirements.

### Target Outcome

The target solution will provide secure document ingestion, automated text and
metadata extraction, configurable classification, confidence-based human
review, durable serverless workflows, search, monitoring, auditing, retention,
and cost-effective storage.

The solution will consume shared regional networking, centralized S3 logging
buckets, organization metadata, and encryption strategy from the AWS Enterprise
Landing Zone Terraform remote state.

**Landing Zone consumption (explicit):** networking, organization metadata, encryption strategy and centralized-logging bucket outputs are consumed from the AWS Enterprise Landing Zone via `data.terraform_remote_state.landing_zone`; none of them is created or duplicated here.

## 4. Background
Legal intake is high-volume, document-format-diverse and confidentiality-sensitive. Quiet periods and bursts alternate, which favours event-driven serverless processing. This is a fictional firm and a design exercise.

## 5. Pain Points
See the list in section 3. Each is addressed by a named capability in sections 15-22.

## 6. Business Goals
Faster and more consistent intake; fewer misfiled documents; quick case retrieval; duplicate detection; visible failures; auditable access; defensible retention/legal-hold handling; low cost when idle. (No quantified targets are claimed.)

## 7. Functional Requirements
*Business requirements* (why) are in section 6. *Functional requirements* (what the system does):
FR1 authenticated upload · FR2 type/size/content validation · FR3 malware scan with quarantine · FR4 exact-duplicate and version detection · FR5 asynchronous text/form/table extraction · FR6 configurable classification · FR7 metadata validation and confidence-based human review · FR8 case association · FR9 metadata and (optional) full-text search · FR10 controlled download · FR11 per-document status tracking · FR12 legal hold · FR13 audit queries.

## 8. Security Requirements
SR1 MFA authentication and tenant-scoped authorisation · SR2 encryption at rest and in transit · SR3 least-privilege IAM per function · SR4 fail-closed malware handling · SR5 no document content in logs/metrics/outputs · SR6 immutable-style audit trail · SR7 separation of duties in review · SR8 no secrets in code or state.

## 9. Confidentiality Requirements
Four levels (STANDARD, CONFIDENTIAL, PRIVILEGED, RESTRICTED); access requires matching clearance; suspected privilege raises the level and forces review; cross-tenant access returns 404; snippets only for cleared documents.

## 10. Records-Management Requirements
Retention periods are set by the firm's records policy (not hard-coded); lifecycle tiering is configurable; legal hold prevents deletion; versioning, backup, replication and hold are distinct mechanisms; audit evidence is retained separately from documents.

## 11. Solution Overview
Cognito + HTTP API -> S3 intake -> EventBridge -> SQS -> Step Functions -> {validate, GuardDuty scan, register, Textract, classify, review, index, finalise}. See `architecture/architecture-overview.md`.

## 12. Landing Zone Integration
* Remote state: bucket `REPLACE-ME-terraform-state-bucket`, key `landing-zone/ENV/terraform.tfstate`, region `us-east-1` (passed as `landing_zone_state_*` variables in tfvars; never in child modules).
* `locals.tf` maps outputs (networks, `log_buckets`, `organization_id/arn`, `key_strategy`, `shared_kms_keys`) and `terraform_data.landing_zone_contract` fails the plan when the contract does not fit.
* Gaps found: null shared KMS ARNs under `aws-managed`; log buckets in us-east-1; no NAT/endpoints exported; no DR replica keys. See `docs/dependencies.md`.

## 13. Architecture Overview
`architecture/architecture-overview.md`, `document-processing-workflow.md`, `search-architecture.md`, `security-architecture.md`.

## 14. Architecture Diagrams
Rendered images show the **intended design**.

| Diagram | File |
|---|---|
| High-level | `architecture/diagrams/high-level-architecture.png` |
| Ingestion | `architecture/diagrams/document-ingestion-flow.png` |
| Processing workflow | `architecture/diagrams/processing-workflow.png` |
| Malware / quarantine | `architecture/diagrams/malware-quarantine.png` |
| Duplicate detection | `architecture/diagrams/duplicate-detection.png` |
| Textract flow | `architecture/diagrams/textract-flow.png` |
| Classification flow | `architecture/diagrams/classification-flow.png` |
| Human review | `architecture/diagrams/human-review-flow.png` |
| Search | `architecture/diagrams/search-architecture.png` |
| Security boundaries | `architecture/diagrams/security-boundaries.png` |
| Observability | `architecture/diagrams/observability-architecture.png` |
| Disaster recovery | `architecture/diagrams/disaster-recovery-architecture.png` |
| Landing Zone dependency | `architecture/diagrams/landing-zone-dependency.png` |

![High-level architecture](architecture/diagrams/high-level-architecture.png)
![Processing workflow](architecture/diagrams/processing-workflow.png)
![Landing Zone dependency](architecture/diagrams/landing-zone-dependency.png)

Draw.io sources: `architecture/drawio/`. Mermaid (GitHub-rendered): `architecture/mermaid/`. Icon sources and licensing: `assets/aws-icons/README.md`. Diagrams are generated by `scripts/generate-diagrams.py`.

## 15. Document Ingestion
`POST /uploads` validates role, tenant, case and file type, then returns a presigned POST with a size limit (default 50 MiB, 300 s). The S3 event is buffered through EventBridge and SQS (DLQ) before `ingest_trigger` starts one execution per document. *Implemented (IaC).*

## 16. File Validation and Malware Scanning
Extension allow-list, size, magic-byte match, password-protected PDF rejection; GuardDuty Malware Protection for S3 (*Optional* flag, required outside dev by policy). Non-clean, unsupported, failed or timed-out scans are quarantined and alerted (fail closed). Disabling scanning is permitted for non-prod only and is logged as `scan_skipped`.

## 17. Document Recognition
Textract `StartDocumentAnalysis` (TABLES, FORMS, SIGNATURES) asynchronous with SNS completion, S3 output and a Step Functions task token. Textract availability in af-south-1 is **unverified**; default region is eu-west-1 behind an explicit data-residency approval flag.

## 18. Classification Strategy
Versioned weighted rules (8 types) -> optional Comprehend fallback -> metadata validation. Scores are rule-match strengths, **not accuracy**. Automated classification and extraction **do not replace legal review**; they can be wrong; legal professionals remain responsible for legal interpretation and decisions. See `docs/classification-strategy.md`.

## 19. Human Review
Any reason code (unknown/low-confidence/ambiguous type, low extraction confidence, missing fields, implausible dates, case problems, suspected privilege) creates a review task via an SQS task-token queue. Reviewers claim, correct and approve/reject; the uploader cannot review their own document; overdue tasks escalate; the workflow times out after 72 h by default.

## 20. Metadata Model
`docs/document-data-model.md`: documents, cases, review_tasks, idempotency tables with GSIs; audit events in S3.

## 21. Search and Retrieval
DynamoDB metadata search by default; OpenSearch full-text *Optional*. Authorisation (tenant, clearance, case membership) is built into every query server-side. `architecture/search-architecture.md`.

## 22. Duplicate and Idempotency Controls
SHA-256 + tenant + case exact-duplicate detection; new-version detection; retried uploads and executions are no-ops; similar documents are never auto-discarded. `architecture/document-processing-workflow.md`.

## 23. AWS Services Used
S3, Textract, Comprehend (optional), Bedrock (optional/future), Step Functions, Lambda, EventBridge, SQS, SNS, DynamoDB, OpenSearch (optional), Athena, Glue, API Gateway, Cognito, IAM, KMS (consumed), Secrets Manager, CloudWatch, X-Ray (optional), GuardDuty, Security Hub/CloudTrail/Config (consumed/assumed), AWS Backup, Macie (future).

## 24. Service Selection Rationale
15-point rationale for 26 services: `architecture/service-selection-rationale.md`.

## 25. Security Controls
`architecture/security-architecture.md`, `docs/threat-model.md`. Encryption by environment:

**Development and Test environments use AWS-managed encryption keys to reduce AWS KMS operational costs and management overhead while maintaining encryption at rest. Production environments use Customer Managed Keys (CMKs) to satisfy governance, auditability, compliance, separation-of-duties, and enterprise security requirements.**

Known gaps: HTTP API has no WAF; presigned URLs are bearer tokens until expiry; Macie and redaction are future.

## 26. Terraform Structure
Root: `provider.tf`, `data.tf`, `locals.tf`, `variables.tf`, `main.tf`, `outputs.tf`, `terraform.tfvars.example` (no `versions.tf`; required providers are in `provider.tf`). 17 required modules (`document-storage`, `document-ingestion`, `file-validation`, `malware-scanning`, `textract`, `classification`, `workflow`, `metadata-store`, `search`, `human-review`, `eventbridge`, `sqs`, `notifications`, `monitoring`, `backup`, `iam`, `security`) plus the shared `lambda-function` module. Feature flags, provider aliases only for DR and Textract regions, variable validation, standard tags, plan-time contract preconditions, deletion protection for prod.

## 27. Remote-State Integration
```backend.tf
data "terraform_remote_state" "landing_zone" {
  backend = "s3"
  config = { bucket = var.landing_zone_state_bucket, key = var.landing_zone_state_key, region = var.landing_zone_state_region, encrypt = true }
}
```
Workload state uses `environments/<env>/backend.tf` (key naming is an assumption). KMS ARNs and other shared values are never output.

## 28. Centralized Logging
Central CloudTrail/Config/GuardDuty/access-log buckets are Landing Zone-owned. This repo creates no duplicates and stores no legal documents or content in them. S3 server access logging is **off** because the Landing Zone access-log bucket is in us-east-1 and S3 requires a same-region target. Before enabling any delivery, see `docs/central-logging-delivery.md` for required bucket-policy permissions, principals, conditions, encryption, ownership, region, retention ownership and the proposed prefixes.

## 29. Deployment Guide
`docs/deployment-guide.md`; `scripts/deploy-<env>.sh`. Stage/prod plans **fail by design** until the Landing Zone exports CMKs.

## 30. Validation Guide
`validation/` (8 procedures) and `scripts/validate.sh`. Local checks run today: 26 Python unit tests, module-wiring static check, `tofu fmt`. `terraform validate` was not run by the author (provider registry unreachable in the build sandbox) - CI runs it.

## 31. Monitoring and Observability
CloudWatch dashboard and alarms (workflow failures, DLQs, queue age, Lambda errors, API 5xx, quarantines, review backlog, OpenSearch red), EMF custom metrics (counts only), X-Ray (optional), optional budget. Account-level monitoring stays in the Landing Zone.

## 32. Records Retention and Legal Hold
`docs/retention-and-legal-hold.md`. Retention periods are a legal decision; optional Object Lock; legal-hold API and bucket.

## 33. Disaster-Recovery Strategy
Optional replication (CRR + RTC) and AWS Backup cross-region copy to eu-west-1 need Landing Zone replica KMS keys. RTO/RPO are unmeasured design targets; redeploying in the DR region is **planned**, not automated. `runbooks/disaster-recovery.md`.

## 34. Cost Optimization
Serverless, on-demand tables, lifecycle tiering, Bucket Keys, AWS-managed keys outside prod, OpenSearch/Comprehend/replication off by default, budget alert option. `docs/cost-and-kms-analysis.md`.

## 35. AWS Well-Architected Review
`architecture/well-architected-review.md` (self-assessment across six pillars).

## 36. Risks and Trade-offs
Classification and extraction accuracy unverified; application-enforced search authorisation; cross-border Textract; HTTP API without WAF; Landing Zone gaps; OpenSearch fixed cost; review timeouts fail workflows.

## 37. Skills Demonstrated
AWS architecture, intelligent document processing, serverless and event-driven design, Step Functions, Textract/Comprehend/Bedrock integration points, search architecture, cloud security and data protection, Terraform module engineering, remote-state and Landing Zone integration, observability, records management, cost optimisation, Well-Architected thinking.

## 38. Interview Talking Points
* **Async at volume:** OCR and scanning take seconds to minutes; queues and workflows absorb bursts without holding connections.
* **Buffering S3 events:** EventBridge + SQS gives retries, DLQs and rate control.
* **Step Functions:** durable state, retries, task-token callbacks for Textract and humans.
* **Textract async:** multi-page documents exceed synchronous limits; SNS completion plus tokens.
* **Confidence and review:** reason codes, thresholds and privilege markers gate automation.
* **Not legal judgment:** classification is advisory; humans decide.
* **Duplicates:** deterministic execution names, idempotency keys, conditional writes.
* **Checksums:** SHA-256 within tenant+case identifies exact duplicates only.
* **Similar documents:** never auto-discarded; they flow through review.
* **Search authorisation:** server-built tenant/clearance/case filters.
* **No content in logs:** allow-listed fields; Step Functions data off.
* **Legal hold:** blocks deletion; retention periods are a legal decision.
* **Versioning:** recovers overwritten/deleted objects.
* **OpenSearch vs DynamoDB:** full-text vs keyed lookups.
* **Serverless cost:** near-zero when idle.
* **DLQs:** failed messages are preserved and redrivable.
* **Consume the LZ:** one source of truth, no drift or duplicate logging.
* **Central logging:** governance and tamper resistance, owned by the platform team.
* **Well-Architected:** each pillar mapped with explicit residual risks.

## 39. Future Enhancements
Advanced Bedrock extraction/summarisation; RAG over authorised legal content; vector search; citation-aware research; custom Comprehend models; SageMaker classification; automated redaction; Macie; e-signature integration; case-management integration; SharePoint and Microsoft 365 ingestion; advanced chain-of-custody; multi-account security architecture; dedicated security and log-archive accounts; automated legal-hold workflows; active/passive cross-region processing; lineage/provenance; review analytics.

## 40. Disclaimer
Educational portfolio project. Not legal advice, not a compliance certification, and not a substitute for review by legal professionals. All sample data is synthetic and labelled. Verify service availability, residency and licensing before use.

---

## Author

**Emmanuel Mulenga** — Multi-Cloud Engineer
- 🌐 [![LinkedIn](https://img.shields.io/badge/LinkedIn-0A66C2?style=flat&logo=linkedin&logoColor=white)](https://www.linkedin.com/in/emmanuel-mulenga)
- 💻 [![GitHub Profile](https://img.shields.io/badge/GitHub-e--mulenga-181717?style=flat&logo=github)](https://github.com/e-mulenga)

---