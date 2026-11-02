"""Indexing and authorised search. Authorisation is applied in the query itself (tenant + clearance + case set)."""
import json

from boto3.dynamodb.conditions import Attr, Key

from common import (LEVELS, BadRequest, NotFound, Principal, api_handler, audit, can_see_case, can_see_document,
                    claims_from, client, env, get_case, get_document, log, opensearch, parse_body, response, table,
                    to_native, update_document, b64d, b64e)

INDEX = "documents"
MAPPING = {"mappings": {"properties": {
    "tenant_id": {"type": "keyword"}, "case_id": {"type": "keyword"}, "client_id": {"type": "keyword"},
    "document_type": {"type": "keyword"}, "confidentiality_level": {"type": "integer"},
    "uploaded_at": {"type": "date"}, "text": {"type": "text"}}}}


def index_document(event, context):
    doc_id = event["document_id"]
    if not env("OPENSEARCH_ENDPOINT"):
        update_document(doc_id, {"index_status": "NOT_ENABLED"})
        return {"indexed": False, "reason": "SEARCH_DISABLED"}
    doc = get_document(doc_id)
    body = json.loads(client("s3").get_object(Bucket=env("BUCKET_PROCESSED"), Key=doc["text_key"])["Body"].read())
    text = "\n".join("\n".join(p["lines"]) for p in body["pages"])[:2_000_000]
    status, _ = opensearch("HEAD", f"/{INDEX}")
    if status == 404:
        opensearch("PUT", f"/{INDEX}", MAPPING)
    status, res = opensearch("PUT", f"/{INDEX}/_doc/{doc_id}", {
        "tenant_id": doc["tenant_id"], "case_id": doc.get("case_id"), "client_id": doc.get("client_id"),
        "document_type": doc.get("document_type"), "confidentiality_level": LEVELS.get(doc.get("confidentiality", "CONFIDENTIAL"), 1),
        "uploaded_at": doc.get("upload_timestamp"), "text": text})
    if status >= 300:
        raise RuntimeError(f"INDEX_FAILED_{status}")
    update_document(doc_id, {"index_status": "INDEXED"})
    return {"indexed": True}


def build_query(p, filters, accessible_cases, text=None):
    """Pure: the authorisation filter is always part of the query."""
    must_filter = [{"term": {"tenant_id": p.tenant_id}},
                   {"range": {"confidentiality_level": {"lte": p.clearance}}}]
    if accessible_cases is not None:
        must_filter.append({"terms": {"case_id": accessible_cases}})
    for f in ("case_id", "client_id", "document_type"):
        if filters.get(f):
            must_filter.append({"term": {f: filters[f]}})
    if filters.get("date_from") or filters.get("date_to"):
        must_filter.append({"range": {"uploaded_at": {k: v for k, v in
                            (("gte", filters.get("date_from")), ("lte", filters.get("date_to"))) if v}}})
    q = {"bool": {"filter": must_filter}}
    if text:
        q["bool"]["must"] = [{"match": {"text": text}}]
    return q


def _accessible_cases(p):
    ids, kwargs = [], {"IndexName": "tenant_index", "KeyConditionExpression": Key("tenant_id").eq(p.tenant_id)}
    while True:
        res = table("TABLE_CASES").query(**kwargs)
        ids += [c["case_id"] for c in to_native(res["Items"]) if can_see_case(p, c)]
        if "LastEvaluatedKey" not in res or len(ids) >= 5000:
            return ids
        kwargs["ExclusiveStartKey"] = res["LastEvaluatedKey"]


def _summary(d):
    return {k: d.get(k) for k in ("document_id", "case_id", "client_id", "document_type", "processing_status",
                                  "upload_timestamp", "confidentiality", "version", "legal_hold")}


@api_handler
def search_api(event, context):
    p = Principal(claims_from(event))
    if event.get("routeKey") == "GET /documents/{documentId}":
        doc = get_document((event.get("pathParameters") or {}).get("documentId", ""))
        if not doc or not can_see_document(p, doc, get_case(doc.get("case_id"))):
            raise NotFound()
        audit("DOCUMENT_VIEWED", doc["document_id"], doc.get("case_id", ""), p.sub)
        return response(200, _summary(doc))
    body = parse_body(event)
    limit = min(int(body.get("limit", 25)), 50)
    text = (body.get("query") or "").strip()
    if body.get("case_id"):
        case = get_case(body["case_id"])
        if not case or not can_see_case(p, case):
            raise NotFound()
    if text:
        if not env("OPENSEARCH_ENDPOINT"):
            raise BadRequest("full-text search is not enabled in this environment")
        cases = [body["case_id"]] if body.get("case_id") else _accessible_cases(p)
        if not cases:
            return response(200, {"items": []})
        q = build_query(p, body, cases, text)
        status, res = opensearch("POST", f"/{INDEX}/_search", {
            "query": q, "size": limit, "_source": ["case_id", "document_type"],
            "highlight": {"fields": {"text": {"fragment_size": 120, "number_of_fragments": 2}}}})
        if status >= 300:
            raise RuntimeError("SEARCH_FAILED")
        items = []
        for h in res.get("hits", {}).get("hits", []):
            items.append({"document_id": h["_id"], "case_id": h["_source"].get("case_id"),
                          "document_type": h["_source"].get("document_type"),
                          "snippets": h.get("highlight", {}).get("text", [])})
        audit("SEARCH_EXECUTED", "", body.get("case_id", ""), p.sub, "", "OK", {"mode": "fulltext", "hits": len(items)})
        return response(200, {"items": items})
    # metadata-only search through DynamoDB indexes (server-side tenant filter)
    flt = Attr("tenant_id").eq(p.tenant_id)
    if body.get("document_type"):
        flt &= Attr("document_type").eq(body["document_type"])
    if body.get("case_id"):
        index, key = "case_index", Key("case_id").eq(body["case_id"])
    elif body.get("client_id"):
        index, key = "client_index", Key("client_id").eq(body["client_id"])
    else:
        raise BadRequest("provide case_id, client_id or query")
    kwargs = {"IndexName": index, "KeyConditionExpression": key, "FilterExpression": flt, "Limit": limit}
    if body.get("next_token"):
        kwargs["ExclusiveStartKey"] = b64d(body["next_token"])
    res = table("TABLE_DOCUMENTS").query(**kwargs)
    case_cache, items = {}, []
    for d in to_native(res["Items"]):
        c = case_cache.setdefault(d.get("case_id"), get_case(d.get("case_id")))
        if can_see_document(p, d, c):
            items.append(_summary(d))
    out = {"items": items}
    if res.get("LastEvaluatedKey"):
        out["next_token"] = b64e(res["LastEvaluatedKey"])
    audit("SEARCH_EXECUTED", "", body.get("case_id", ""), p.sub, "", "OK", {"mode": "metadata", "hits": len(items)})
    return response(200, out)
