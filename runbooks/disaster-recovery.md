# Runbook: Disaster Recovery

Applies to a deployed environment. Do not paste document content or client names into tickets or chat.

1. Declare the incident and decide failover with the business owner.
2. Confirm Landing Zone DR outputs (eu-west-1 network, replica KMS keys).
3. Deploy the workload stack in the DR region (requires parameterising `primary_region`; not automated - **planned**).
4. Point DNS/clients at the DR API; restore tables from Backup/PITR copies; use replicated buckets.
5. Validate with `validation/disaster-recovery-validation.md`. Targets are unmeasured design assumptions.
