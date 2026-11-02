# Runbook: Restore Document

Applies to a deployed environment. Do not paste document content or client names into tickets or chat.

1. Identify the bucket/key (document item `storage`).
2. Overwritten/deleted object: restore the previous S3 version (copy the version over the key or remove the delete marker).
3. Table data: DynamoDB PITR to a new table, then reconcile.
4. Larger loss: AWS Backup recovery point restore.
5. Record the restore in the audit trail and ticket.
