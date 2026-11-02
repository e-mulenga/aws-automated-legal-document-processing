# Technical Design

* **Language/runtime:** Python 3.12, arm64, one shared package (`lambda/src`), 21 functions grouped by module.
* **Terraform:** root composition + 18 modules (17 required + `lambda-function`). Deterministic names/ARNs are computed in root locals so modules never form dependency cycles.
* **Landing Zone contract:** `terraform_data.landing_zone_contract` preconditions fail the plan when the LZ output does not fit (contract version, regions, CMK requirement for stage/prod, DR keys, residency approval, access-log region).
* **Functions:** ingestion (`upload_api`, `download_api`, `ingest_trigger`); validation (`validate_upload`, `check_scan_status`, `quarantine_document`); registry (`register_document`, `associate_case`, `finalize_document`, `handle_failure`, `legal_hold`); extraction (`textract_start`, `textract_complete`, `extraction_postprocess`); classification (`classify_document`, `validate_metadata`); review (`review_intake`, `review_api`, `review_escalation`); search (`index_document`, `search_api`).
* **State layout** in the state machine: `$.validation.out`, `$.scan.out`, `$.registration.out`, `$.extraction_job`, `$.extraction.out`, `$.classification.out`, `$.metadata.out`, `$.review`, `$.association.out`, `$.indexing.out`, `$.final.out`.
* **Testing:** pure logic unit tests (`lambda/tests`), module-wiring static check, `terraform validate` in CI. 