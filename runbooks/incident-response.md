# Runbook: Incident Response

Applies to a deployed environment. Do not paste document content or client names into tickets or chat.

1. Triage the alert (`<prefix>-alerts`/`-security` topics, dashboard).
2. Contain: disable the Cognito user or app client, or set API throttle to 0, if unauthorised access is suspected.
3. Preserve evidence: do not delete audit/CloudTrail data; export Athena results (`queries/document-audit`).
4. Identify scope by correlation_id/document_id; involve the privacy officer and legal counsel for confidential/privileged exposure.
5. Eradicate, recover, and record lessons learned. Notification obligations are a legal decision.
