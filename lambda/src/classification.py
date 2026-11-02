"""Rules-based document classification and metadata validation (+ optional Comprehend / Bedrock)."""
import json
import os
import re
from datetime import datetime, timezone

from common import audit, client, env, get_case, get_document, log, update_document

_RULES_PATH = os.path.join(os.path.dirname(__file__), "rules", "classification-rules.json")
with open(_RULES_PATH) as _f:
    RULES = json.load(_f)


# ------------------------------------------------------------ pure logic
def score_types(text, rules=RULES):
    """Return list of (type, confidence, matched_weight) sorted desc. confidence = min(1, matched/required)."""
    low = text.lower()
    out = []
    for name, spec in rules["types"].items():
        matched = sum(w for pat, w in spec["patterns"] if re.search(pat, low))
        out.append((name, min(1.0, matched / spec["required_weight"]), matched))
    return sorted(out, key=lambda t: (-t[1], -t[2], t[0]))


def extract_fields(text, doc_type, rules=RULES):
    fields = {}
    for fname, rx in rules["types"].get(doc_type, {}).get("fields", {}).items():
        m = re.search(rx, text, re.I)
        if m:
            fields[fname] = m.group(1).strip()
    return fields


def detect_privilege(text, rules=RULES):
    low = text.lower()
    return any(m in low for m in rules["privilege_markers"])


def parse_date(value):
    for fmt in ("%d %B %Y", "%B %d, %Y", "%d %b %Y", "%Y-%m-%d", "%d/%m/%Y", "%d %B, %Y"):
        try:
            return datetime.strptime(value.strip().rstrip("."), fmt).replace(tzinfo=timezone.utc)
        except ValueError:
            continue
    return None


def decide_review(classification, extraction, fields, doc, case, cls_threshold, ext_threshold, now=None):
    """Return list of reason codes; non-empty => human review required."""
    now = now or datetime.now(timezone.utc)
    reasons = []
    dt = classification.get("document_type")
    if dt in (None, "UNKNOWN"):
        reasons.append("UNKNOWN_TYPE")
    elif classification.get("confidence", 0) < cls_threshold:
        reasons.append("LOW_CLASSIFICATION_CONFIDENCE")
    elif classification.get("margin", 1) < 0.1:
        reasons.append("AMBIGUOUS_CLASSIFICATION")
    if extraction.get("avg_confidence", 0) / 100.0 < ext_threshold:
        reasons.append("LOW_EXTRACTION_CONFIDENCE")
    required = RULES["types"].get(dt, {}).get("required_fields", [])
    if any(r not in fields for r in required):
        reasons.append("MISSING_REQUIRED_FIELDS")
    for k, v in fields.items():
        if k.endswith("_date"):
            d = parse_date(v)
            if d is None:
                reasons.append("DATE_UNPARSEABLE")
            elif d.year < 1950 or d > now.replace(year=now.year + 10):
                reasons.append("DATE_IMPLAUSIBLE")
    if not case:
        reasons.append("CASE_NOT_FOUND")
    elif case.get("status", "OPEN") != "OPEN":
        reasons.append("CASE_NOT_OPEN")
    if classification.get("privilege_suspected") and doc.get("confidentiality") not in ("PRIVILEGED", "RESTRICTED"):
        reasons.append("PRIVILEGE_SUSPECTED")
    return sorted(set(reasons))


# ------------------------------------------------------------ handlers
def _load_text(key):
    body = json.loads(client("s3").get_object(Bucket=env("BUCKET_PROCESSED"), Key=key)["Body"].read())
    return "\n".join("\n".join(p["lines"]) for p in body["pages"]), body.get("fields", [])


def _comprehend(text):
    arn = env("COMPREHEND_ENDPOINT_ARN")
    resp = client("comprehend").classify_document(Text=text[:4500], EndpointArn=arn)
    top = max(resp.get("Classes", []), key=lambda c: c["Score"], default=None)
    return (top["Name"], top["Score"]) if top else (None, 0.0)


def classify_document(event, context):
    doc_id = event["document_id"]
    text, kv = _load_text(event["extraction"]["out"]["text_key"])
    ranked = score_types(text)
    top, conf, _ = ranked[0]
    margin = conf - (ranked[1][1] if len(ranked) > 1 else 0.0)
    method = "rules"
    if conf == 0:
        top = "UNKNOWN"
    if env("COMPREHEND_ENDPOINT_ARN") and conf < float(env("CLASSIFICATION_THRESHOLD", "0.8")):
        try:
            name, score = _comprehend(text)
            if name in RULES["types"] and score > conf:
                top, conf, margin, method = name, score, score, "comprehend"
        except Exception as exc:
            log("comprehend_failed", error_code=type(exc).__name__)
    fields = extract_fields(text, top)
    for pair in kv:  # forms key/values: keep only those matching known field names (no free-form capture)
        norm = re.sub(r"\W+", "_", pair["key"].lower()).strip("_")
        if norm in RULES["types"].get(top, {}).get("fields", {}) and norm not in fields:
            fields[norm] = pair["value"]
    result = {"document_type": top, "confidence": round(conf, 3), "margin": round(margin, 3), "method": method,
              "rules_version": RULES["rules_version"], "privilege_suspected": detect_privilege(text), "fields": fields}
    update_document(doc_id, {"document_type": top, "classification": {k: v for k, v in result.items() if k != "fields"},
                             "fields": fields})
    audit("DOCUMENT_CLASSIFIED", doc_id, "", "system", event.get("correlation_id", ""), "OK",
          {"document_type": top, "confidence": result["confidence"], "method": method})
    return result


def validate_metadata(event, context):
    doc_id = event["document_id"]
    doc = get_document(doc_id)
    cls = event["classification"]["out"]
    ext = event["extraction"]["out"]
    reasons = decide_review(cls, ext, cls.get("fields", {}), doc, get_case(doc.get("case_id")),
                            float(env("CLASSIFICATION_THRESHOLD", "0.8")), float(env("EXTRACTION_THRESHOLD", "0.85")))
    confidentiality = doc.get("confidentiality", "CONFIDENTIAL")
    if "PRIVILEGE_SUSPECTED" in reasons:
        confidentiality = "PRIVILEGED"  # fail safe upward while awaiting review
    update_document(doc_id, {"confidentiality": confidentiality,
                             "processing_status": "REVIEW_REQUIRED" if reasons else "INDEXING",
                             "review_reasons": reasons})
    return {"review_required": bool(reasons), "reasons": reasons or ["NONE"], "confidentiality": confidentiality}
