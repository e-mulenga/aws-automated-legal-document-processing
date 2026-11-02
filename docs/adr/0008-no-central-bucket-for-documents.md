# ADR-0008: Never store documents in central log buckets

Status: Accepted

## Context
Governance and blast-radius separation.

## Decision
Dedicated workload buckets; documented delivery requirements for logs only.

## Consequences
S3 access logging disabled while LZ bucket is in another region.
