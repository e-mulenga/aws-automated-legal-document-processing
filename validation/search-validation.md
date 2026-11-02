# Search Validation

Status: **procedure only** - these checks have not been executed against a deployed environment. Record evidence (date, environment, result) when you run them.

| # | Check | Expected |
|---|---|---|
| 1 | Metadata search by case | Only own-tenant documents |
| 2 | Search as paralegal for a PRIVILEGED document | Not returned |
| 3 | Cross-tenant GET /documents/{id} | 404 |
| 4 | Full-text without OpenSearch | 400 explicit |
| 5 | Full-text with OpenSearch | Results limited to accessible cases; snippets only for cleared documents |
| 6 | Tamper with next_token | No cross-tenant results |
