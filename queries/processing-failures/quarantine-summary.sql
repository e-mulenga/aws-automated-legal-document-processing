-- Quarantined uploads by reason.
SELECT dt, json_extract_scalar(detail, '$.reason') AS reason, count(*) AS documents
FROM {{database}}.audit_events
WHERE event_type = 'DOCUMENT_QUARANTINED'
  AND dt >= date_format(date_add('day', -30, current_date), '%Y-%m-%d')
GROUP BY dt, json_extract_scalar(detail, '$.reason')
ORDER BY dt DESC;
