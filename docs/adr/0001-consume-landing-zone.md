# ADR-0001: Consume the Landing Zone, never recreate it

Status: Accepted

## Context
Shared networking, org metadata, encryption strategy and central logging already exist.

## Decision
Read them via terraform_remote_state; add plan-time contract preconditions.

## Consequences
Tight coupling to the LZ contract; gaps must be fixed in the LZ, not worked around by creating duplicates.
