#!/usr/bin/env bash
# Usage: test-duplicate-detection.sh <case_id>
# Uploads the same synthetic file twice with different idempotency keys; the second should end as DUPLICATE.
set -euo pipefail
cd "$(dirname "$0")"; source ./_api.sh
python3 generate-sample-pdfs.py >/dev/null
./upload-synthetic-document.sh "${1:?case_id}" ../sample-data/synthetic-contract.pdf "dup-a-$(date +%s)"
sleep 90
./upload-synthetic-document.sh "$1" ../sample-data/synthetic-contract.pdf "dup-b-$(date +%s)"
echo "Check the second document_id: processing_status should become DUPLICATE (same tenant + case + SHA-256)."
