# ADR-0007: OpenSearch is optional

Status: Accepted

## Context
Fixed cost and VPC dependencies.

## Decision
Feature flag; DynamoDB metadata search by default; explicit rejection of free-text when disabled.

## Consequences
Reduced search capability in dev.
