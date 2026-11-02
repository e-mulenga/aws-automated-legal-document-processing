"""Human review: task intake, review API (list/claim/decide) and overdue escalation."""
import hashlib
import json
import time

from boto3.dynamodb.conditions import Attr, Key
from botocore.exceptions import ClientError

from common import (LEVELS, REVIEW_GROUPS, BadRequest, Forbidden, NotFound, Principal, api_handler, audit,
                    can_see_document, claims_from, client, env, get_case, get_document, log, metric, now_iso,
                    parse_body, response, table, to_native, update_document, b64d, b64e)

PUBLIC_FIELDS = ["review_id", "document_id", "case_id", "review_status", "reasons", "due_at", "claimed_by",
                 "created_at", "document_type", "confidentiality"]


def review_intake(event, context):
    failures = []
    for rec in event.get("Records", []):
        try:
            msg = json.loads(rec["body"])
            doc = get_document(msg["document_id"])
            review_id = "rv-" + hashlib.sha256(msg["task_token"].encode()).hexdigest()[:24]  # SQS redelivery-safe
            hours = int(env("MAX_REVIEW_AGE_HOURS", "72"))
            item = {"review_id": review_id, "document_id": doc["document_id"], "tenant_id": doc["tenant_id"],
                    "case_id": doc.get("case_id", ""), "review_status": "OPEN", "reasons": msg.get("reasons", []),
                    "task_token": msg["task_token"], "uploaded_by": doc.get("uploaded_by", ""),
                    "created_at": now_iso(), "due_at": now_iso(), "document_type": doc.get("document_type", "UNKNOWN"),
                    "confidentiality": doc.get("confidentiality", "CONFIDENTIAL"),
                    "due_epoch": int(time.time()) + hours * 1800}
            item["due_at"] = time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime(item["due_epoch"]))
            try:
                table("TABLE_REVIEW_TASKS").put_item(Item=item, ConditionExpression="attribute_not_exists(review_id)")
            except ClientError as e:
                if e.response["Error"]["Code"] != "ConditionalCheckFailedException":
                    raise
            update_document(doc["document_id"], {"processing_status": "REVIEW_REQUIRED", "review_id": review_id})
            audit("REVIEW_REQUESTED", doc["document_id"], doc.get("case_id", ""), "system", msg.get("correlation_id", ""),
                  "OK", {"reasons": msg.get("reasons", [])})
            metric("ReviewRequired")
        except Exception as exc:
            log("review_intake_failed", error_code=type(exc).__name__)
            failures.append({"itemIdentifier": rec["messageId"]})
    return {"batchItemFailures": failures}


def _public(item):
    return {k: item[k] for k in PUBLIC_FIELDS if k in item}  # never expose task_token


def _load_task(p, review_id):
    task = to_native(table("TABLE_REVIEW_TASKS").get_item(Key={"review_id": review_id}).get("Item"))
    if not task or task.get("tenant_id") != p.tenant_id:
        raise NotFound()
    doc = get_document(task["document_id"])
    if not doc or not can_see_document(p, doc, get_case(doc.get("case_id"))):
        raise NotFound()
    return task, doc


def check_separation_of_duties(task, p):
    """Reviewer may not be the uploader (enforced server-side)."""
    if task.get("uploaded_by") == p.sub:
        raise Forbidden("separation of duties")


@api_handler
def review_api(event, context):
    p = Principal(claims_from(event))
    p.require_any(REVIEW_GROUPS)
    route = event.get("routeKey", "")
    rid = (event.get("pathParameters") or {}).get("reviewId")
    if route == "GET /reviews":
        qs = event.get("queryStringParameters") or {}
        status = qs.get("status", "OPEN")
        if status not in ("OPEN", "IN_REVIEW"):
            raise BadRequest("invalid status")
        kwargs = {"IndexName": "status_index", "KeyConditionExpression": Key("review_status").eq(status),
                  "FilterExpression": Attr("tenant_id").eq(p.tenant_id), "Limit": 50}
        if qs.get("next_token"):
            kwargs["ExclusiveStartKey"] = b64d(qs["next_token"])
        res = table("TABLE_REVIEW_TASKS").query(**kwargs)
        items = [t for t in to_native(res["Items"]) if LEVELS.get(t.get("confidentiality", "CONFIDENTIAL"), 1) <= p.clearance]
        body = {"items": [_public(t) for t in items]}
        if res.get("LastEvaluatedKey"):
            body["next_token"] = b64e(res["LastEvaluatedKey"])
        return response(200, body)
    task, doc = _load_task(p, rid)
    if route == "GET /reviews/{reviewId}":
        out = _public(task)
        out["extracted_fields"] = doc.get("fields", {})
        out["classification"] = doc.get("classification", {})
        audit("REVIEW_VIEWED", doc["document_id"], doc.get("case_id", ""), p.sub)
        return response(200, out)
    check_separation_of_duties(task, p)
    if route == "POST /reviews/{reviewId}/claim":
        try:
            table("TABLE_REVIEW_TASKS").update_item(
                Key={"review_id": rid}, UpdateExpression="SET review_status = :n, claimed_by = :u, claimed_at = :t",
                ConditionExpression="review_status = :o",
                ExpressionAttributeValues={":n": "IN_REVIEW", ":o": "OPEN", ":u": p.sub, ":t": now_iso()})
        except ClientError as e:
            if e.response["Error"]["Code"] == "ConditionalCheckFailedException":
                return response(409, {"error": "already_claimed"})
            raise
        update_document(doc["document_id"], {"processing_status": "IN_REVIEW"})
        audit("REVIEW_CLAIMED", doc["document_id"], doc.get("case_id", ""), p.sub)
        return response(200, {"review_id": rid, "review_status": "IN_REVIEW"})
    if route == "POST /reviews/{reviewId}/decision":
        return _decide(p, task, doc, parse_body(event))
    raise NotFound()


def build_corrections(body, valid_types):
    corrections = {}
    if "document_type" in body:
        if body["document_type"] not in valid_types:
            raise BadRequest("invalid document_type")
        corrections["document_type"] = body["document_type"]
    if "confidentiality" in body:
        if body["confidentiality"] not in LEVELS:
            raise BadRequest("invalid confidentiality")
        corrections["confidentiality"] = body["confidentiality"]
    if "case_id" in body:
        corrections["case_id"] = str(body["case_id"])
    if isinstance(body.get("fields"), dict):
        corrections["fields"] = {str(k)[:60]: str(v)[:200] for k, v in body["fields"].items()}
    return corrections


def _decide(p, task, doc, body):
    from classification import RULES
    decision = body.get("decision")
    if decision not in ("APPROVED", "REJECTED"):
        raise BadRequest("decision must be APPROVED or REJECTED")
    if task.get("claimed_by") != p.sub or task.get("review_status") != "IN_REVIEW":
        raise Forbidden("task not claimed by caller")
    corrections = build_corrections(body, set(RULES["types"]))
    if "case_id" in corrections:
        case = get_case(corrections["case_id"])
        if not case or case.get("tenant_id") != p.tenant_id or case.get("status", "OPEN") != "OPEN":
            raise BadRequest("invalid case_id")
    if LEVELS.get(corrections.get("confidentiality", doc.get("confidentiality", "CONFIDENTIAL")), 1) > p.clearance:
        raise Forbidden("clearance")
    if decision == "REJECTED" and not body.get("reason_code"):
        raise BadRequest("reason_code required")
    tasks = table("TABLE_REVIEW_TASKS")
    try:  # lock the task so two callers cannot both send the callback
        tasks.update_item(Key={"review_id": task["review_id"]}, UpdateExpression="SET review_status = :d",
                          ConditionExpression="review_status = :i AND claimed_by = :u",
                          ExpressionAttributeValues={":d": "DECIDING", ":i": "IN_REVIEW", ":u": p.sub})
    except ClientError as e:
        if e.response["Error"]["Code"] == "ConditionalCheckFailedException":
            return response(409, {"error": "conflict"})
        raise
    if decision == "APPROVED" and corrections:
        update_document(doc["document_id"], corrections)
    try:
        client("stepfunctions").send_task_success(
            taskToken=task["task_token"], output=json.dumps({"decision": decision, "reviewed_at": now_iso()}))
    except ClientError as e:
        code = e.response["Error"]["Code"]
        state = "EXPIRED" if code in ("TaskDoesNotExist", "TaskTimedOut", "InvalidToken") else "IN_REVIEW"
        tasks.update_item(Key={"review_id": task["review_id"]}, UpdateExpression="SET review_status = :s",
                          ExpressionAttributeValues={":s": state})
        log("callback_failed", error_code=code)
        return response(409 if state == "EXPIRED" else 502, {"error": "callback_failed"})
    tasks.update_item(Key={"review_id": task["review_id"]},
                      UpdateExpression="SET review_status = :s, decided_by = :u, decided_at = :t, decision = :d REMOVE task_token",
                      ExpressionAttributeValues={":s": "DECIDED", ":u": p.sub, ":t": now_iso(), ":d": decision})
    audit("REVIEW_DECIDED", doc["document_id"], doc.get("case_id", ""), p.sub, "", decision,
          {"corrected_fields": sorted(corrections), "reason_code": body.get("reason_code", "")})
    return response(200, {"review_id": task["review_id"], "decision": decision})


def review_escalation(event, context):
    tasks = table("TABLE_REVIEW_TASKS")
    now = int(time.time())
    overdue, backlog = [], 0
    for status in ("OPEN", "IN_REVIEW"):
        kwargs = {"IndexName": "status_index", "KeyConditionExpression": Key("review_status").eq(status)}
        while True:
            res = tasks.query(**kwargs)
            for t in to_native(res["Items"]):
                backlog += 1
                if t.get("due_epoch", now + 1) < now and not t.get("escalated_at"):
                    overdue.append(t["review_id"])
            if "LastEvaluatedKey" not in res:
                break
            kwargs["ExclusiveStartKey"] = res["LastEvaluatedKey"]
    metric("ReviewBacklog", backlog)
    for rid in overdue:
        try:
            tasks.update_item(Key={"review_id": rid}, UpdateExpression="SET escalated_at = :t",
                              ConditionExpression="attribute_not_exists(escalated_at)", ExpressionAttributeValues={":t": now_iso()})
        except ClientError:
            continue
    if overdue:
        client("sns").publish(TopicArn=env("TOPIC_ALERTS"), Subject="DocuLaw review tasks overdue",
                              Message=f"{len(overdue)} review task(s) overdue: {', '.join(overdue[:20])}")
        metric("ReviewsEscalated", len(overdue))
    return {"backlog": backlog, "escalated": len(overdue)}
