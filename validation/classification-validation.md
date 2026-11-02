# Classification Validation

Status: **procedure only** - these checks have not been executed against a deployed environment. Record evidence (date, environment, result) when you run them.

| # | Check | Expected |
|---|---|---|
| 1 | Run each synthetic sample | Expected type from `sample-data/README.md` |
| 2 | Blank/unknown text | UNKNOWN_TYPE -> review |
| 3 | Text with privilege marker | PRIVILEGE_SUSPECTED, confidentiality PRIVILEGED |
| 4 | Missing required field | MISSING_REQUIRED_FIELDS -> review |
| 5 | Measure accuracy on approved de-identified samples | Record results (none claimed in this repo) |
