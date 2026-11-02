#!/usr/bin/env bash
# Deploys the stage environment. Requires AWS credentials for the workload account and read access to the
# Landing Zone state. Review the plan before applying. Nothing here has been run against a real account by the author.
set -euo pipefail
cd "$(dirname "$0")/.."
ENV=stage
terraform init -reconfigure -backend-config=environments/$ENV/backend.hcl
terraform fmt -check -recursive
terraform validate
terraform plan -var-file=environments/$ENV/terraform.tfvars -out=$ENV.tfplan
read -r -p "Apply this plan? [y/N] " ANSWER
[[ "$ANSWER" =~ ^[Yy]$ ]] || { echo "aborted"; exit 1; }
terraform apply "$ENV.tfplan"
