# Validation Checklist

Status: **procedure only** - these checks have not been executed against a deployed environment. Record evidence (date, environment, result) when you run them.

| # | Check | Expected |
|---|---|---|
| 1 | Run unit tests and wiring check (`scripts/validate.sh`) | All pass |
| 2 | terraform fmt/validate | No errors |
| 3 | tflint/checkov/trivy | No unresolved high findings (document accepted risks) |
| 4 | Stage/prod plan with current LZ | Fails on CMK precondition (expected until LZ exports CMKs) |
| 5 | Dev plan | Succeeds; no LZ resources created |
| 6 | Run each validation document below | Evidence recorded |
