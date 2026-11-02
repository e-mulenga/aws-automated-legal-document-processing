# Classification Strategy

1. **Rules first** (`lambda/src/rules/classification-rules.json`, versioned): weighted regex patterns per type; confidence = `min(1, matched_weight / required_weight)`. This is a *rule-match strength*, not a probability and not measured accuracy.
2. **Optional Comprehend** (custom classifier endpoint) only when the rule score is below `classification_confidence_threshold` (default 0.8).
3. **Optional Bedrock** is reserved (Future): wiring exists, invocation does not.
4. **Metadata validation** adds review reasons: `UNKNOWN_TYPE`, `LOW_CLASSIFICATION_CONFIDENCE`, `AMBIGUOUS_CLASSIFICATION` (margin < 0.1), `LOW_EXTRACTION_CONFIDENCE`, `MISSING_REQUIRED_FIELDS`, `DATE_UNPARSEABLE`, `DATE_IMPLAUSIBLE`, `CASE_NOT_FOUND`, `CASE_NOT_OPEN`, `PRIVILEGE_SUSPECTED` (raises confidentiality to PRIVILEGED until reviewed).

Classification can be wrong or incomplete. Any reason code forces human review. Legal professionals remain responsible for interpretation and decisions. No accuracy figures are claimed; measure on approved samples before relying on thresholds.
