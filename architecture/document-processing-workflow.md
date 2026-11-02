# Document Processing Workflow

State machine: `<name_prefix>-document-workflow` (Standard, logging ALL with execution data excluded, X-Ray optional).

| Step | Function / service | On error |
|---|---|---|
| ValidateFile | `validate_upload` | `ValidationRejected` -> quarantine (UNSUPPORTED); other -> HandleFailure |
| WaitForScan / CheckScan | `check_scan_status` (GuardDuty tag) | IN_PROGRESS loops; THREATS_FOUND/UNSUPPORTED/FAILED/TIMEOUT -> quarantine |
| RegisterDocument | `register_document` | duplicate -> Finalize(DUPLICATE) |
| StartExtraction | `textract_start` + `waitForTaskToken` | timeout/failure -> HandleFailure |
| PostprocessExtraction | `extraction_postprocess` | HandleFailure |
| Classify / ValidateMetadata | `classify_document`, `validate_metadata` | HandleFailure |
| HumanReview | SQS `waitForTaskToken` | timeout -> HandleFailure (ReviewTimeout) |
| AssociateCase / IndexDocument | `associate_case`, `index_document` | index failure -> COMPLETED with `index_status = PENDING` |
| FinalizeDocument | `finalize_document` | HandleFailure |

## Idempotency

* Execution name `doc-<sha256(document_id)[:40]>`: a retried S3 event cannot start a second run.
* Upload idempotency key (`Idempotency-Key` header) maps to one document id.
* `register_document` returns the stored outcome when re-invoked.
* Textract `ClientRequestToken = document_id`.
* Review ids derive from the task token hash so SQS redelivery cannot create two tasks.

## Duplicate classes

| Class | Rule | Action |
|---|---|---|
| Exact duplicate | same tenant + case + SHA-256 | status DUPLICATE, link to original, no reprocessing |
| New version | same case + filename, different content | processed as new version (version + 1, `supersedes`) |
| Retried upload / processing | same document id / execution name | no-op |
| Similar but not identical | - | **never auto-discarded**; goes through the normal flow (a reviewer may decide) |

Identical content in a *different* case is not treated as a duplicate.
