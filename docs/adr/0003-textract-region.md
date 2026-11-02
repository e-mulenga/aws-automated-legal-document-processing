# ADR-0003: Textract region and residency gate

Status: Accepted

## Context
Textract is assumed unavailable in af-south-1.

## Decision
Run Textract in a configurable region, stage a transient copy there and require explicit approval flag.

## Consequences
Cross-border processing needs legal approval; prod default fails the plan until decided.
