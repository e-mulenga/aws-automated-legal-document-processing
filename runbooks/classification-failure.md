# Runbook: Classification Failure

Applies to a deployed environment. Do not paste document content or client names into tickets or chat.

1. Unexpected UNKNOWN_TYPE or wrong types: review recent rule-version changes (`rules_version`).
2. Inspect audit `DOCUMENT_CLASSIFIED` events (`queries/case-search/classification-distribution.sql`) - scores are heuristic.
3. Adjust rules via pull request with tests; do not hand-edit production.
4. Reviewers correct individual documents; corrections are audited.
