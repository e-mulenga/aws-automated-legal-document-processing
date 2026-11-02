-- Distribution of assigned types and rule-match strength (heuristic score, not accuracy).
SELECT json_extract_scalar(detail, '$.document_type') AS document_type,
       json_extract_scalar(detail, '$.method') AS method,
       count(*) AS documents,
       avg(cast(json_extract_scalar(detail, '$.confidence') AS double)) AS avg_rule_score
FROM {{database}}.audit_events
WHERE event_type = 'DOCUMENT_CLASSIFIED'
  AND dt >= date_format(date_add('day', -30, current_date), '%Y-%m-%d')
GROUP BY 1, 2
ORDER BY documents DESC;
