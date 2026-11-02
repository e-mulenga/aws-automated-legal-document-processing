# ADR-0002: Asynchronous workflow with Step Functions Standard

Status: Accepted

## Context
Documents take seconds to hours (OCR, malware scan, human review).

## Decision
Buffer via SQS, orchestrate with Step Functions Standard and task tokens.

## Consequences
Durable, auditable; per-transition cost; 256 KB payload limit.
