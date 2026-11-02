# Search Architecture

Two access patterns, two stores:

| Need | Store | Why |
|---|---|---|
| Authoritative lookups by document/case/client/checksum/status | DynamoDB (+GSIs) | cheap, consistent, serverless |
| Full-text, highlighting, facets | OpenSearch (**optional**, `enable_opensearch`) | inverted index |
| Audit/analytics | Athena over audit JSON | serverless SQL |

## Authorisation (server-side)

`search_api` derives tenant, groups and clearance from verified JWT claims and builds the query itself. The OpenSearch query always includes: `tenant_id` term, `confidentiality_level <= clearance`, and a `case_id` terms filter from the cases the caller may see (respecting case membership lists). Client-supplied filters can only narrow results. Without OpenSearch, full-text requests are rejected explicitly (HTTP 400) instead of silently falling back.

Cross-tenant lookups return 404 (not 403) to avoid enumeration. Snippets are only returned for documents the caller is cleared for.

## Index content risk

The index holds full document text. Treat it as confidential data: encrypted at rest/in transit, IAM-only policy limited to the two search roles, VPC mode available (needs Landing Zone NAT/endpoints, none exported today).

## Failure handling

Index failure does not fail the document: it completes with `index_status = PENDING` and an alarm-able signal; see `runbooks/search-index-failure.md`.
