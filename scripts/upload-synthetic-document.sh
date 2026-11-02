#!/usr/bin/env bash
# Usage: upload-synthetic-document.sh <case_id> <file.pdf> [idempotency-key]
# Uploads a SYNTHETIC document through the controlled presigned-POST flow. Never use real client documents in dev.
set -euo pipefail
source "$(dirname "$0")/_api.sh"
CASE_ID="${1:?case_id}"; FILE="${2:?file}"; IDEM="${3:-$(date +%s)}"
RESP=$(api -X POST "$API_ENDPOINT/uploads" -H "Idempotency-Key: $IDEM" \
  -d "{\"filename\":\"$(basename "$FILE")\",\"case_id\":\"$CASE_ID\",\"content_type\":\"application/pdf\"}")
DOC_ID=$(echo "$RESP" | python3 -c 'import sys,json; print(json.load(sys.stdin)["document_id"])')
URL=$(echo "$RESP" | python3 -c 'import sys,json; print(json.load(sys.stdin)["upload"]["url"])')
ARGS=$(echo "$RESP" | python3 -c 'import sys,json; f=json.load(sys.stdin)["upload"]["fields"]; print(" ".join(f"-F {k}={v}" for k,v in f.items()))')
# shellcheck disable=SC2086
curl -sS -o /dev/null -w "upload http=%{http_code}\n" $ARGS -F "file=@${FILE};type=application/pdf" "$URL"
echo "document_id=$DOC_ID"
