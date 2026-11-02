-- Documents finalised per case in the last 30 days (audit view; authoritative metadata is in DynamoDB).
SELECT case_id, count(*) AS completed_documents
FROM {{database}}.audit_events
WHERE event_type = 'DOCUMENT_FINALIZED' AND status = 'COMPLETED'
  AND dt >= date_format(date_add('day', -30, current_date), '%Y-%m-%d')
GROUP BY case_id
ORDER BY completed_documents DESC;
