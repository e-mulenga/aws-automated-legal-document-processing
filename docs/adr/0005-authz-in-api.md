# ADR-0005: Authorisation enforced in the API/query layer

Status: Accepted

## Context
OpenSearch has no per-tenant model here.

## Decision
Build tenant, clearance and case filters server-side; 404 on mismatch.

## Consequences
Application bug risk; mitigated by tests.
