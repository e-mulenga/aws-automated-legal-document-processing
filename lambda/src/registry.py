"""Document registry: duplicate detection, case association, finalisation, failure handling, legal hold."""
import json
from boto3.dynamodb.conditions import Attr, Key
from botocore.exceptions import ClientError

from common import (HOLD_GROUPS, BadRequest, Forbidden, NotFound, Principal, api_handler, audit, claims_from,
                    client, env, get_case, get_document, log, metric, now_iso, parse_body, put_event, response,
                    safe_filename, table, to_native, update_document)


# ------------------------------------------------------------ duplicate detection (pure)
def classify_duplicate(doc, candidates):
    """Return (outcome, related_doc_id, version).

    Classes (no semantic auto-discard - only byte-identical content is auto-handled):
      EXACT_DUPLICATE  same tenant+case and identical SHA-256 already registered
      NEW_VERSION      same case + filename, different content
      NEW              anything else (identical content in another case is NOT a duplicate)
    """
    live = [c for c in candidates
            if c["document_id"] != doc["document_id"]
            and c.get("processing_status") in {"REGISTERED", "EXTRACTING", "CLASSIFYING", "REVIEW_REQUIRED",
                                               "IN_REVIEW", "INDEXING", "COMPLETED"}]
    for c in live:
        if c.get("tenant_id") == doc["tenant_id"] and c.get("case_id") == doc.get("case_id") \
                and c.get("sha256") == doc["sha256"]:
            return "EXACT_DUPLICATE", c["document_id"], c.get("version", 1)
    same_name = [c for c in live if c.get("case_id") == doc.get("case_id")
                 and c.get("original_filename") == doc.get("original_filename")]
    if same_name:
        top = max(same_name, key=lambda c: c.get("version", 1))
        return "NEW_VERSION", top["document_id"], top.get("version", 1) + 1
    return "NEW", None, 1


def register_document(event, context):
    doc_id = event["document_id"]
    doc = get_document(doc_id)
    if doc.get("processing_status") == "REGISTERED" or doc.get("registered_outcome"):  # idempotent retry
        return {"outcome": doc.get("registered_outcome", "NEW"), "version": doc.get("version", 1),
                "validated_key": doc.get("storage", {}).get("key"), "duplicate_of": doc.get("duplicate_of")}
    sha = event["validation"]["out"]["sha256"]
    doc["sha256"] = sha
    tc = f"{doc['tenant_id']}#{sha}"
    items = []
    q = table("TABLE_DOCUMENTS").query(IndexName="checksum_index", KeyConditionExpression=Key("tenant_checksum").eq(tc))
    items += to_native(q["Items"])
    if doc.get("case_id"):
        q2 = table("TABLE_DOCUMENTS").query(IndexName="case_index", KeyConditionExpression=Key("case_id").eq(doc["case_id"]),
                                            FilterExpression=Attr("original_filename").eq(doc.get("original_filename")))
        items += to_native(q2["Items"])
    outcome, related, version = classify_duplicate(doc, items)
    s3 = client("s3")
    s3.delete_object(Bucket=event["bucket"], Key=event["key"]) if outcome == "EXACT_DUPLICATE" else None
    result = {"outcome": outcome, "version": version, "duplicate_of": related, "validated_key": None}
    if outcome == "EXACT_DUPLICATE":
        update_document(doc_id, {"processing_status": "DUPLICATE", "duplicate_of": related, "tenant_checksum": tc,
                                 "registered_outcome": outcome})
        audit("DOCUMENT_DUPLICATE", doc_id, doc.get("case_id", ""), "system", event.get("correlation_id", ""),
              "DUPLICATE", {"duplicate_of": related})
        metric("DocumentsDuplicate")
        return result
    vkey = f"{doc['tenant_id']}/{doc.get('case_id', 'unassigned')}/{doc_id}/original/{safe_filename(doc.get('original_filename'))}"
    s3.copy_object(Bucket=env("BUCKET_VALIDATED"), Key=vkey, CopySource={"Bucket": event["bucket"], "Key": event["key"]})
    s3.delete_object(Bucket=event["bucket"], Key=event["key"])
    update_document(doc_id, {"processing_status": "REGISTERED", "tenant_checksum": tc, "version": version,
                             "supersedes": related, "registered_outcome": outcome,
                             "storage": {"bucket": env("BUCKET_VALIDATED"), "key": vkey}})
    audit("DOCUMENT_REGISTERED", doc_id, doc.get("case_id", ""), "system", event.get("correlation_id", ""),
          "OK", {"outcome": outcome, "version": version})
    result["validated_key"] = vkey
    return result


def associate_case(event, context):
    doc_id = event["document_id"]
    doc = get_document(doc_id)  # re-read: a reviewer may have corrected case/type
    case = get_case(doc.get("case_id"))
    if not case or case.get("tenant_id") != doc["tenant_id"] or case.get("status", "OPEN") != "OPEN":
        raise ValueError("CASE_ASSOCIATION_INVALID")
    update_document(doc_id, {"processing_status": "INDEXING", "case_associated_at": now_iso()})
    audit("CASE_ASSOCIATED", doc_id, doc["case_id"], "system", event.get("correlation_id", ""))
    return {"case_id": doc["case_id"]}


def finalize_document(event, context):
    doc_id, mode = event["document_id"], event.get("finalize_mode", "COMPLETED")
    doc = get_document(doc_id)
    cid = event.get("correlation_id", "")
    if mode == "COMPLETED":
        processed_key = (event.get("extraction", {}).get("out") or {}).get("text_key")
        fields = {"processing_status": "COMPLETED", "completed_at": now_iso()}
        if "index_error" in event:
            fields["index_status"] = "PENDING"
        update_document(doc_id, fields)
        case = get_case(doc.get("case_id"))
        if case and case.get("legal_hold"):
            _apply_hold(doc, "CASE_HOLD", "system")
        put_event("Document.Completed", {"document_id": doc_id, "case_id": doc.get("case_id"),
                                         "document_type": doc.get("document_type")})
        metric("DocumentsCompleted")
    elif mode == "REJECTED":
        update_document(doc_id, {"processing_status": "REJECTED", "completed_at": now_iso()})
        put_event("Document.Rejected", {"document_id": doc_id, "case_id": doc.get("case_id")})
        metric("DocumentsRejected")
    else:
        put_event("Document.Duplicate", {"document_id": doc_id, "case_id": doc.get("case_id")})
    audit("DOCUMENT_FINALIZED", doc_id, doc.get("case_id", ""), "system", cid, mode)
    return {"status": mode}


def _apply_hold(doc, reason, actor):
    s3 = client("s3")
    src = doc["storage"]
    dest = f"{doc['tenant_id']}/{doc['case_id']}/{doc['document_id']}/{src['key'].split('/')[-1]}"
    kwargs = {}
    if env("ENABLE_OBJECT_LOCK") == "true":
        kwargs["ObjectLockLegalHoldStatus"] = "ON"
    s3.copy_object(Bucket=env("BUCKET_LEGAL_HOLD"), Key=dest, CopySource={"Bucket": src["bucket"], "Key": src["key"]}, **kwargs)
    update_document(doc["document_id"], {"legal_hold": True, "legal_hold_reason": reason,
                                         "legal_hold_key": dest, "legal_hold_at": now_iso()})
    audit("LEGAL_HOLD_PLACED", doc["document_id"], doc.get("case_id", ""), actor, "", "OK", {"reason": reason})
    return dest


def _release_hold(doc, actor):
    if doc.get("legal_hold_key") and env("ENABLE_OBJECT_LOCK") == "true":
        client("s3").put_object_legal_hold(Bucket=env("BUCKET_LEGAL_HOLD"), Key=doc["legal_hold_key"],
                                           LegalHold={"Status": "OFF"})
    update_document(doc["document_id"], {"legal_hold": False})
    audit("LEGAL_HOLD_RELEASED", doc["document_id"], doc.get("case_id", ""), actor)


@api_handler
def legal_hold(event, context):
    p = Principal(claims_from(event))
    p.require_any(HOLD_GROUPS)
    doc = get_document((event.get("pathParameters") or {}).get("documentId", ""))
    if not doc or doc.get("tenant_id") != p.tenant_id:
        raise NotFound()
    body = parse_body(event)
    hold = body.get("hold")
    if not isinstance(hold, bool):
        raise BadRequest("hold must be boolean")
    if doc.get("processing_status") != "COMPLETED":
        raise BadRequest("only completed documents can be placed on hold")
    if hold:
        reason = str(body.get("reason_code", ""))[:40]
        if not reason:
            raise BadRequest("reason_code required")
        if not doc.get("legal_hold"):
            _apply_hold(doc, reason, p.sub)
    else:
        if not (p.groups & {"records-manager", "admin"}):
            raise Forbidden("release requires records-manager")
        _release_hold(doc, p.sub)
    return response(200, {"document_id": doc["document_id"], "legal_hold": hold})


def handle_failure(event, context):
    doc_id = event["document_id"]
    err = event.get("error", {}) or {}
    code = str(err.get("Error", "UNKNOWN"))[:60]  # never persist Cause text: may echo content
    s3 = client("s3")
    doc = get_document(doc_id) or {}
    src = (doc.get("storage") or {})
    candidates = [(src.get("bucket"), src.get("key")), (event.get("bucket"), event.get("key"))]
    for bucket, key in candidates:
        if not (bucket and key):
            continue
        try:
            s3.copy_object(Bucket=env("BUCKET_FAILED"), Key=f"{doc.get('tenant_id', 'unknown')}/{doc_id}/{key.split('/')[-1]}",
                           CopySource={"Bucket": bucket, "Key": key})
            if bucket == env("BUCKET_INTAKE"):
                s3.delete_object(Bucket=bucket, Key=key)
            break
        except ClientError:
            continue
    update_document(doc_id, {"processing_status": "FAILED", "failure_code": code})
    client("sns").publish(TopicArn=env("TOPIC_ALERTS"), Subject="DocuLaw processing failure",
                          Message=f"document_id={doc_id} error={code} correlation_id={event.get('correlation_id', '')}")
    audit("DOCUMENT_FAILED", doc_id, doc.get("case_id", ""), "system", event.get("correlation_id", ""), "FAILED", {"error": code})
    metric("DocumentsFailed")
    return {"status": "FAILED", "failure_code": code}
