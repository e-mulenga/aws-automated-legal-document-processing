# Runbook: Rollback

Applies to a deployed environment. Do not paste document content or client names into tickets or chat.

1. Terraform changes: `scripts/rollback.sh <env> <git-ref>` (reviewed plan, confirmation).
2. Lambda code: redeploy the previous commit (the package is built from `lambda/src`).
3. Data is not rolled back by Terraform; use `restore-document.md`.
4. Never roll back by deleting buckets or tables.
