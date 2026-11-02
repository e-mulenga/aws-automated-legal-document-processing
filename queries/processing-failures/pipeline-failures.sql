-- Failed documents by error code.
SELECT dt, json_extract_scalar(detail, '$.error') AS error_code, count(*) AS documents
FROM {{database}}.audit_events
WHERE event_type = 'DOCUMENT_FAILED'
  AND dt >= date_format(date_add('day', -14, current_date), '%Y-%m-%d')
GROUP BY dt, json_extract_scalar(detail, '$.error')
ORDER BY dt DESC;
