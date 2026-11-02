# Runbook: Processing Failure

Applies to a deployed environment. Do not paste document content or client names into tickets or chat.

1. Find the failed execution (Step Functions console, state FAILED) and the `failure_code` on the document.
2. Check Lambda errors and the DLQs (`scripts/test-failure-recovery.sh`).
3. The object is in the failed bucket under `<tenant>/<document_id>/`.
4. Fix the cause, then re-upload (new upload) or restart with the same input after clearing the failed state per counsel/records policy.
5. Redrive DLQ messages with `aws sqs start-message-move-task` only after the cause is fixed.
