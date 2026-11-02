-- Legal hold placements and releases.
SELECT event_time, event_type, actor, case_id, document_id, json_extract_scalar(detail, '$.reason') AS reason
FROM {{database}}.audit_events
WHERE event_type IN ('LEGAL_HOLD_PLACED', 'LEGAL_HOLD_RELEASED')
ORDER BY event_time DESC;
