# Human Review Validation

Status: **procedure only** - these checks have not been executed against a deployed environment. Record evidence (date, environment, result) when you run them.

| # | Check | Expected |
|---|---|---|
| 1 | List reviews as reviewer | Only OPEN tasks of own tenant within clearance |
| 2 | Claim twice | Second claim 409 |
| 3 | Uploader tries to claim/decide own document | 403 |
| 4 | Decide APPROVED with corrections | Workflow resumes; audit shows corrected field names only |
| 5 | Decide REJECTED without reason_code | 400 |
| 6 | Let a task exceed max age | Escalation alert, then workflow timeout -> FAILED |
