#!/usr/bin/env bash
# Rolls back by re-applying a previously reviewed plan/commit. Document data is NOT rolled back by Terraform:
# use S3 versioning / AWS Backup (runbooks/restore-document.md). Usage: rollback.sh <env> <git-ref>
set -euo pipefail
ENV="${1:?env}"; REF="${2:?git ref}"
cd "$(dirname "$0")/.."
git checkout "$REF" -- .
terraform init -reconfigure -backend-config="environments/$ENV/backend.hcl"
terraform plan -var-file="environments/$ENV/terraform.tfvars" -out="$ENV.rollback.tfplan"
read -r -p "Apply rollback plan for $ENV? [y/N] " A; [[ "$A" =~ ^[Yy]$ ]] || exit 1
terraform apply "$ENV.rollback.tfplan"
