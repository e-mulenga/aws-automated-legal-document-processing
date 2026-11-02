# ADR-0006: AWS-managed keys in dev/test, CMKs in prod

Status: Accepted

## Context
KMS operational cost vs governance needs.

## Decision
Follow the Landing Zone key_strategy; stage/prod require CMKs by precondition.

## Consequences
Stage/prod blocked until LZ exports CMKs.
