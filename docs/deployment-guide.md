# Deployment Guide

Prerequisites: Terraform >= 1.10, AWS credentials for the workload account with read access to the Landing Zone state, the Landing Zone applied with contract version "2".

1. Run local gates: `./scripts/validate.sh`.
2. `terraform init -backend-config=environments/dev/backend.hcl`.
3. Review `environments/dev/terraform.tfvars` (owner, cost centre; supply `notification_emails` with `-var` at apply time, never commit them).
4. `./scripts/deploy-dev.sh` (plan, confirm, apply).
5. Create a Cognito test user (admin-create) with `custom:tenant_id` and a group; seed a case (see `docs/document-data-model.md`).
6. Run `scripts/test-processing-workflow.sh <case_id>` with synthetic data.
7. Stage/prod: plans **fail by design** until the Landing Zone exports CMKs (and replica keys for DR) - see `docs/dependencies.md`. Prod also requires `enable_deletion_protection` and `enable_backup` and an explicit decision on cross-border Textract.

## RTO/RPO
Assumptions for planning only: RPO ~ minutes for replicated objects (S3 RTC target 15 min) and PITR for tables; RTO hours (restore + redeploy in DR region; compute is serverless and redeployable).
