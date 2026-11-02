# Runbook: Textract Failure

Applies to a deployed environment. Do not paste document content or client names into tickets or chat.

1. Symptoms: executions timing out in StartExtraction or FAILED with TextractFailed.
2. Check Textract service health/quotas in the configured region and the SNS topic subscription to `textract_complete`.
3. Check the Textract publish role and staging bucket permissions.
4. Confirm the region setting and the residency approval still match policy.
5. Re-run affected documents after recovery.
