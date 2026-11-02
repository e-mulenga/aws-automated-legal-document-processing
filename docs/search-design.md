# Search Design

* Request: `POST /search {query?, case_id?, client_id?, document_type?, date_from?, date_to?, limit, next_token?}`; `GET /documents/{id}`.
* Metadata search uses DynamoDB (`case_index`/`client_index`) with tenant filter and per-item authorisation.
* Full-text uses OpenSearch when enabled; the authorisation filter is built server-side (see `architecture/search-architecture.md`).
* Pagination tokens are opaque; tenant filtering is re-applied on every page.
* Search events are audited (counts only, not query text).
