#!/usr/bin/env bash
# Usage: test-search.sh <case_id> [text]   (full-text needs enable_opensearch = true)
set -euo pipefail
cd "$(dirname "$0")"; source ./_api.sh
CASE_ID="${1:?case_id}"
echo "metadata search:"; api -X POST "$API_ENDPOINT/search" -d "{\"case_id\":\"$CASE_ID\"}"; echo
if [ -n "${2:-}" ]; then echo "full-text search:"; api -X POST "$API_ENDPOINT/search" -d "{\"case_id\":\"$CASE_ID\",\"query\":\"$2\"}"; echo; fi
