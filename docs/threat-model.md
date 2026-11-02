# Threat Model (STRIDE summary)

| Threat | Example | Mitigation | Residual |
|---|---|---|---|
| Spoofing | Stolen token | Cognito MFA, short-lived tokens | Token theft until expiry |
| Tampering | Edited audit | no-delete policy, optional Object Lock | LZ-level admin |
| Repudiation | Denied access | audit events with actor and correlation id | Audit write failure raises metric only |
| Information disclosure | Cross-tenant search | server-side tenant/clearance/case filters, 404 on mismatch | Logic bugs; index holds full text |
| Information disclosure | Content in logs | log allow-list, SFN execution data off | Third-party libs |
| Denial of service | Upload flood | API throttling, SQS buffer, max concurrency | Cost growth |
| Elevation | Reviewer approves own upload | uploader != reviewer enforced | Collusion |
| Malware | Infected upload | GuardDuty, fail-closed quarantine | Scanner evasion |
| Poisoned documents | Prompt injection (Bedrock future) | Bedrock disabled; guardrails | Future risk |
| Supply chain | Dependency compromise | minimal deps (boto3 runtime), pinned providers, CI scanning | Provider trust |
