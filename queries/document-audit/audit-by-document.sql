-- Full audit trail for one document. Replace the document id before running.
SELECT event_time, event_type, actor, status, correlation_id, detail
FROM {{database}}.audit_events
WHERE dt >= date_format(date_add('day', -30, current_date), '%Y-%m-%d')
  AND document_id = '00000000-0000-0000-0000-000000000000'
ORDER BY event_time;
