-- Volume finalised per month: input for retention and storage-cost planning.
SELECT substr(dt, 1, 7) AS month, status, count(*) AS documents
FROM {{database}}.audit_events
WHERE event_type = 'DOCUMENT_FINALIZED'
GROUP BY substr(dt, 1, 7), status
ORDER BY month DESC;
