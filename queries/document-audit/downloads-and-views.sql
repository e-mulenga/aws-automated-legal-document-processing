-- Who accessed documents (download URLs, views, searches) in the last 7 days.
SELECT dt, actor, event_type, count(*) AS events
FROM {{database}}.audit_events
WHERE dt >= date_format(date_add('day', -7, current_date), '%Y-%m-%d')
  AND event_type IN ('DOWNLOAD_URL_ISSUED', 'DOCUMENT_VIEWED', 'SEARCH_EXECUTED', 'DOWNLOAD_DENIED')
GROUP BY dt, actor, event_type
ORDER BY dt DESC, events DESC;
