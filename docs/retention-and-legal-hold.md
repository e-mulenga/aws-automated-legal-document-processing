# Retention and Legal Hold

* **Retention periods are a legal/records decision, not hard-coded here.** Variables control technical lifecycle (IA/Glacier transition, quarantine/failed/export expiry, noncurrent versions).
* **Legal hold:** `PUT /documents/{id}/legal-hold` (attorney/records-manager/admin) copies the document to the legal-hold bucket and, when `enable_object_lock = true`, sets S3 Object Lock legal hold. Release requires records-manager/admin. Case-level `legal_hold` applies automatically at finalisation. Holds prevent deletion; they do not change classification.
* **Object Lock:** optional; COMPLIANCE mode retention cannot be shortened, so prod defaults to GOVERNANCE until counsel decides.
* **Versioning vs backup vs replication vs hold:** versioning recovers overwritten/deleted objects; AWS Backup gives independent recovery points; replication is a DR copy; legal hold prevents deletion for legal reasons.
* This repository does not claim any specific regulatory compliance.
