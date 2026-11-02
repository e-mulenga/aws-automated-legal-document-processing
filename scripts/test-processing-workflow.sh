#!/usr/bin/env bash
# Usage: test-processing-workflow.sh <case_id>
# Generates synthetic PDFs, uploads one, and polls its metadata until a terminal status.
set -euo pipefail
cd "$(dirname "$0")"; source ./_api.sh
python3 generate-sample-pdfs.py >/dev/null
OUT=$(./upload-synthetic-document.sh "${1:?case_id}" ../sample-data/synthetic-contract.pdf)
DOC_ID=$(echo "$OUT" | sed -n 's/^document_id=//p')
for i in $(seq 1 60); do
  STATUS=$(api "$API_ENDPOINT/documents/$DOC_ID" | python3 -c 'import sys,json; print(json.load(sys.stdin).get("processing_status","?"))')
  echo "[$i] $STATUS"
  case "$STATUS" in COMPLETED|REVIEW_REQUIRED|IN_REVIEW|QUARANTINED|FAILED|DUPLICATE|REJECTED) exit 0;; esac
  sleep 10
done
echo "timed out waiting for a terminal/waiting status"; exit 1
