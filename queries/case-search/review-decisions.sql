-- Review outcomes and corrected fields (field names only, never values).
SELECT dt, actor, status AS decision, json_extract(detail, '$.corrected_fields') AS corrected_fields, count(*) AS decisions
FROM {{database}}.audit_events
WHERE event_type = 'REVIEW_DECIDED'
  AND dt >= date_format(date_add('day', -30, current_date), '%Y-%m-%d')
GROUP BY dt, actor, status, json_extract(detail, '$.corrected_fields')
ORDER BY dt DESC;
