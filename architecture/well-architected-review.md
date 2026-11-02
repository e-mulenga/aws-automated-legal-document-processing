# Well-Architected Review (self-assessment)

This is a design self-review, not an AWS Well-Architected Tool result.

| Pillar | Alignment | Trade-off / risk |
|---|---|---|
| Operational Excellence | IaC modules, runbooks, alarms, structured logs, validation docs | Alarm thresholds untuned; runbooks untested in a live environment |
| Security | Fail-closed scanning, least privilege, server-side authorisation, CMKs in prod, no content in logs | HTTP API lacks WAF; presigned URL bearer risk; privileged material in search index |
| Reliability | SQS buffering, DLQs, idempotency, Step Functions retries, PITR, optional replication | Textract region dependency; review timeout fails the workflow; DR restores untested |
| Performance Efficiency | Async Textract, DynamoDB GSIs, optional OpenSearch | Large PDFs bounded by 50 MiB default and Lambda memory; scan wait up to ~5 min |
| Cost Optimization | Serverless, on-demand tables, lifecycle tiering, AWS-managed keys outside prod, OpenSearch off by default | OpenSearch, Comprehend endpoint and replication are fixed/duplicated costs when enabled |
| Sustainability | arm64 Lambda, lifecycle tiering, short-lived staging data | Duplicate storage from versioning/replication |

## Specific risks

* **Classification accuracy risk** - rules are heuristic; scores are *match strengths*, not measured accuracy. No accuracy results are claimed. Low scores, ambiguity, missing fields, suspected privilege and unknown types route to human review. Legal professionals remain responsible for interpretation.
* **Extraction accuracy risk** - Textract confidence is reported per line; below-threshold documents go to review. Accuracy on real legal documents is not measured here.
* **Search authorization risk** - authorisation is application-enforced; a bug in `build_query`/`can_see_*` could leak. Mitigated by unit tests and the mandatory filters; residual risk remains until independent testing.
* **Sensitive outputs are protected** - outputs expose identifiers only; KMS ARNs, emails and secrets are never output; Athena results are encrypted.
* **Residency** - using Textract outside af-south-1 is cross-border processing; gated and unapproved by default in prod.
* **Landing Zone gaps** - see `docs/dependencies.md` (null CMKs, log buckets in us-east-1, no NAT/endpoints, no replica keys).

## Recommendations

Independent penetration test of the API; load test; measure classification/extraction accuracy on approved, de-identified samples; add Macie; add CloudFront+WAF; verify Textract/GuardDuty availability in af-south-1.
