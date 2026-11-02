-- Denied or anomalous access attempts.
SELECT event_time, actor, event_type, document_id, status
FROM {{database}}.audit_events
WHERE dt >= date_format(date_add('day', -7, current_date), '%Y-%m-%d')
  AND status = 'DENIED'
ORDER BY event_time DESC;
