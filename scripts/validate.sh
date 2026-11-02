#!/usr/bin/env bash
# Local quality gates. Terraform steps need provider downloads (network); Python steps do not.
set -euo pipefail
cd "$(dirname "$0")/.."
python3 scripts/check-module-wiring.py
python3 -m unittest discover -s lambda/tests -v
terraform fmt -check -recursive
terraform init -backend=false -input=false >/dev/null
terraform validate
command -v tflint >/dev/null && tflint --recursive || echo "tflint not installed (skipped)"
command -v checkov >/dev/null && checkov -d . --quiet --framework terraform || echo "checkov not installed (skipped)"
command -v trivy >/dev/null && trivy config --severity HIGH,CRITICAL . || echo "trivy not installed (skipped)"
