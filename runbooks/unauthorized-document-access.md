# Runbook: Unauthorized Document Access

Applies to a deployed environment. Do not paste document content or client names into tickets or chat.

1. Trigger: DENIED events (`queries/document-audit/denied-access.sql`), user report, or security alert.
2. Disable the affected user, revoke sessions, and expire outstanding presigned URLs by rotating the role if needed.
3. Determine what was accessed (`downloads-and-views.sql`).
4. Escalate to counsel/privacy officer for privileged or confidential material.
5. Review group-to-clearance mapping and case membership lists.
