# Runbook: Queue Backlog

Applies to a deployed environment. Do not paste document content or client names into tickets or chat.

1. Alarm: oldest message age or review backlog.
2. Ingest queue: check Step Functions throttling and Lambda concurrency; raise `ingest_max_concurrency` cautiously (Textract quotas).
3. Review queue: add reviewers; check escalations; confirm tasks are not stuck IN_REVIEW.
4. Do not purge queues containing unprocessed documents.
