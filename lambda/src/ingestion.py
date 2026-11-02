"""Ingestion: controlled upload/download URLs and workflow start."""
import hashlib
import json
from botocore.exceptions import ClientError

from common import (UPLOAD_GROUPS, BadRequest, NotFound, Principal, api_handler, audit, can_see_case,
                    can_see_document, claims_from, client, env, extension, get_case, get_document, log,
                    metric, new_id, now_iso, parse_body, response, safe_filename, table, update_document,
                    Forbidden, LEVELS)


@api_handler
def upload_api(event, context):
    p = Principal(claims_from(event))
    p.require_any(UPLOAD_GROUPS)
    body = parse_body(event)
    filename = safe_filename(body.get("filename"))
    ext = extension(filename)
    if ext not in env("ALLOWED_EXTENSIONS").split(","):
        raise BadRequest("unsupported file type")
    case_id = body.get("case_id")
    case = get_case(case_id)
    if not case or not can_see_case(p, case):
        raise NotFound()
    if case.get("status", "OPEN") != "OPEN":
        raise BadRequest("case is not open")
    confidentiality = body.get("confidentiality", case.get("default_confidentiality", "CONFIDENTIAL"))
    if confidentiality not in LEVELS or LEVELS[confidentiality] > p.clearance:
        raise BadRequest("invalid confidentiality level")

    idem = (event.get("headers") or {}).get("idempotency-key")
    idem_key = f"{p.tenant_id}#{idem}" if idem else None
    document_id = new_id()
    if idem_key:
        try:
            table("TABLE_IDEMPOTENCY").put_item(
                Item={"idempotency_key": idem_key, "document_id": document_id,
                      "expires_at": int(__import__("time").time()) + 86400},
                ConditionExpression="attribute_not_exists(idempotency_key)")
        except ClientError as e:
            if e.response["Error"]["Code"] != "ConditionalCheckFailedException":
                raise
            document_id = table("TABLE_IDEMPOTENCY").get_item(Key={"idempotency_key": idem_key})["Item"]["document_id"]
            log("upload_replayed", document_id=document_id)

    key = f"uploads/{p.tenant_id}/{document_id}/{filename}"
    ttl = int(env("UPLOAD_URL_TTL", "300"))
    max_bytes = int(env("MAX_UPLOAD_BYTES"))
    post = client("s3").generate_presigned_post(
        Bucket=env("BUCKET_INTAKE"), Key=key,
        Fields={"Content-Type": body.get("content_type", "application/octet-stream")},
        Conditions=[["content-length-range", 1, max_bytes],
                    {"Content-Type": body.get("content_type", "application/octet-stream")}],
        ExpiresIn=ttl)
    try:
        table("TABLE_DOCUMENTS").put_item(
            Item={"document_id": document_id, "tenant_id": p.tenant_id, "case_id": case_id,
                  "client_id": case.get("client_id", "UNASSIGNED"), "processing_status": "UPLOAD_PENDING",
                  "upload_timestamp": now_iso(), "uploaded_by": p.sub, "original_filename": filename,
                  "confidentiality": confidentiality, "source_key": key,
                  "correlation_id": document_id},
            ConditionExpression="attribute_not_exists(document_id)")
        audit("UPLOAD_URL_ISSUED", document_id, case_id, p.sub, document_id)
        metric("UploadUrlsIssued")
    except ClientError as e:
        if e.response["Error"]["Code"] != "ConditionalCheckFailedException":
            raise
    return response(201, {"document_id": document_id, "upload": post, "expires_in": ttl})


@api_handler
def download_api(event, context):
    p = Principal(claims_from(event))
    document_id = (event.get("pathParameters") or {}).get("documentId", "")
    doc = get_document(document_id)
    if not doc or not can_see_document(p, doc, get_case(doc.get("case_id"))):
        audit("DOWNLOAD_DENIED", document_id, "", p.sub, document_id, "DENIED")
        raise NotFound()
    storage = doc.get("storage")
    if doc.get("processing_status") != "COMPLETED" or not storage:
        raise BadRequest("document is not available for download")
    url = client("s3").generate_presigned_url(
        "get_object", ExpiresIn=int(env("DOWNLOAD_URL_TTL", "120")),
        Params={"Bucket": storage["bucket"], "Key": storage["key"],
                "ResponseContentDisposition": f'attachment; filename="{safe_filename(doc.get("original_filename"))}"'})
    audit("DOWNLOAD_URL_ISSUED", document_id, doc.get("case_id", ""), p.sub, document_id)
    metric("DownloadUrlsIssued")
    return response(200, {"url": url, "expires_in": int(env("DOWNLOAD_URL_TTL", "120"))})


def ingest_trigger(event, context):
    """SQS batch of EventBridge S3 'Object Created' events -> Step Functions executions."""
    failures = []
    sfn = client("stepfunctions")
    for rec in event.get("Records", []):
        try:
            detail = json.loads(rec["body"]).get("detail", {})
            bucket, key = detail["bucket"]["name"], detail["object"]["key"]
            parts = key.split("/")
            if len(parts) < 4 or parts[0] != "uploads":
                log("ignored_key")
                continue
            tenant_id, document_id = parts[1], parts[2]
            doc = get_document(document_id)
            if not doc or doc.get("tenant_id") != tenant_id:
                log("unknown_document", document_id=document_id)
                continue
            exec_input = {"document_id": document_id, "correlation_id": doc.get("correlation_id", document_id),
                          "tenant_id": tenant_id, "bucket": bucket, "key": key,
                          "version_id": detail["object"].get("version-id"), "started_at": int(__import__("time").time())}
            try:
                sfn.start_execution(stateMachineArn=env("STATE_MACHINE_ARN"),
                                    name="doc-" + hashlib.sha256(document_id.encode()).hexdigest()[:40],
                                    input=json.dumps(exec_input))
                update_document(document_id, {"processing_status": "RECEIVED"},
                                condition="processing_status = :p", values={":p": "UPLOAD_PENDING"})
                metric("DocumentsReceived")
            except ClientError as e:
                code = e.response["Error"]["Code"]
                if code == "ExecutionAlreadyExists":
                    log("retried_upload", document_id=document_id)  # idempotent retry
                elif code == "ConditionalCheckFailedException":
                    pass
                else:
                    raise
        except Exception as exc:
            log("ingest_failed", error_code=type(exc).__name__)
            failures.append({"itemIdentifier": rec["messageId"]})
    return {"batchItemFailures": failures}
