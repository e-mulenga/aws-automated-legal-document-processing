#!/usr/bin/env bash
# Checks dead-letter queue depth and prints the redrive command. Does not delete anything.
set -euo pipefail
cd "$(dirname "$0")/.."
PREFIX="${NAME_PREFIX:-doculaw-${ENV:-dev}}"
for q in ingest-dlq review-dlq events-dlq; do
  URL=$(aws sqs get-queue-url --queue-name "$PREFIX-$q" --query QueueUrl --output text)
  N=$(aws sqs get-queue-attributes --queue-url "$URL" --attribute-names ApproximateNumberOfMessagesVisible --query 'Attributes.ApproximateNumberOfMessagesVisible' --output text)
  echo "$PREFIX-$q: $N message(s)"
done
echo "Redrive after fixing the cause: aws sqs start-message-move-task --source-arn <dlq-arn> (see runbooks/processing-failure.md)"
