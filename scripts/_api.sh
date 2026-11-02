# Shared helpers (sourced). Required env: API_ENDPOINT, ID_TOKEN (Cognito ID token of a test user).
: "${API_ENDPOINT:?set API_ENDPOINT (terraform output api_endpoint)}"
: "${ID_TOKEN:?set ID_TOKEN (Cognito ID token for a test user in group paralegal/attorney)}"
api() { curl -sS -H "Authorization: Bearer ${ID_TOKEN}" -H "Content-Type: application/json" "$@"; }
