#!/usr/bin/env bash
# Destroys a NON-PRODUCTION environment. Refuses prod. Buckets with deletion protection must be emptied/unprotected first.
set -euo pipefail
ENV="${1:?env (dev|stage)}"
[ "$ENV" != "prod" ] || { echo "refusing to destroy prod with this script"; exit 1; }
cd "$(dirname "$0")/.."
terraform init -reconfigure -backend-config="environments/$ENV/backend.hcl"
read -r -p "Type the environment name '$ENV' to destroy: " A; [ "$A" = "$ENV" ] || exit 1
terraform destroy -var-file="environments/$ENV/terraform.tfvars"
