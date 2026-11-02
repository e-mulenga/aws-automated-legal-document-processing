#!/usr/bin/env bash
# Deploys the prod environment. Requires AWS credentials for the workload account and read access to the
# Landing Zone state. Review the plan before applying. Nothing here has been run against a real account by the author.
set -euo pipefail
cd "$(dirname "$0")/.."
ENV=prod
terraform init -reconfigure -backend-config=environments/$ENV/backend.hcl
terraform fmt -check -recursive
terraform validate
terraform plan -var-file=environments/$ENV/terraform.tfvars -out=$ENV.tfplan
echo
echo "PRODUCTION: review the plan above. Confirm legal/privacy sign-off for any cross-border processing."
read -r -p "Type 'apply-prod' to continue: " ANSWER
[ "$ANSWER" = "apply-prod" ] || { echo "aborted"; exit 1; }
terraform apply "$ENV.tfplan"
