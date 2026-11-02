# Extraction Validation

Status: **procedure only** - these checks have not been executed against a deployed environment. Record evidence (date, environment, result) when you run them.

| # | Check | Expected |
|---|---|---|
| 1 | Process synthetic PDF | Text JSON in processed bucket; staging objects removed |
| 2 | Inspect logs | No document text or filenames |
| 3 | Kill Textract callback (stale token) | Execution fails by timeout -> FAILED + alert |
| 4 | Low-quality scan | LOW_EXTRACTION_CONFIDENCE review |
| 5 | Cross-region setting without approval flag | Plan fails |
