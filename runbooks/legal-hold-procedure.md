# Runbook: Legal Hold Procedure

Applies to a deployed environment. Do not paste document content or client names into tickets or chat.

1. Counsel or the records manager issues the hold instruction (outside this system).
2. Apply with `PUT /documents/{id}/legal-hold {"hold":true,"reason_code":"..."}` or set the case `legal_hold` flag.
3. Verify the copy in the legal-hold bucket and the audit event `LEGAL_HOLD_PLACED`.
4. Release only on written instruction (records-manager/admin). Retention periods are a legal decision.
