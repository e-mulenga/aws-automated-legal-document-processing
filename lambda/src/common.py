"""Shared helpers for DocuLaw Lambda functions.

Design rules (see docs/security-architecture.md):
  * Logs carry an ALLOW-LIST of safe fields only. Document text, filenames,
    party names and extracted values are never logged.
  * Audit events are written as one-line JSON to the audit bucket, partitioned
    by dt= for Athena. They carry identifiers and outcome codes, never content.
  * Authorisation is enforced server-side from verified JWT claims.
"""
import base64
import json
import logging
import os
import re
import time
import uuid
from datetime import datetime, timezone
from decimal import Decimal

import boto3
from botocore.config import Config

PRIMARY_REGION = os.environ.get("PRIMARY_REGION", "af-south-1")
_CFG = Config(retries={"max_attempts": 5, "mode": "standard"}, signature_version="s3v4")

_clients = {}


def client(service, region=None):
    key = (service, region or PRIMARY_REGION)
    if key not in _clients:
        _clients[key] = boto3.client(service, region_name=key[1], config=_CFG)
    return _clients[key]


_resource = None


def ddb():
    global _resource
    if _resource is None:
        _resource = boto3.resource("dynamodb", region_name=PRIMARY_REGION, config=_CFG)
    return _resource


def table(env_name):
    return ddb().Table(os.environ[env_name])


def env(name, default=""):
    return os.environ.get(name, default)


# ---------------------------------------------------------------- logging
SAFE_LOG_FIELDS = {
    "event", "document_id", "case_id", "tenant_id", "correlation_id", "status",
    "outcome", "error_code", "state", "count", "duration_ms", "size_bytes",
    "job_id", "review_id", "reason_codes", "attempt", "http_status", "route",
}

_logger = logging.getLogger("doculaw")
_logger.setLevel(env("LOG_LEVEL", "INFO"))


def log(event, **fields):
    """Structured log with an allow-list: unknown fields are dropped."""
    safe = {k: v for k, v in fields.items() if k in SAFE_LOG_FIELDS}
    _logger.info(json.dumps({"event": event, **safe}, default=str))


def metric(name, value=1, unit="Count", **dims):
    """CloudWatch Embedded Metric Format line (counts only, no content)."""
    ns = env("POWERTOOLS_METRICS_NAMESPACE", "DocuLaw/Processing")
    dim_keys = ["Environment"] + sorted(dims)
    doc = {
        "_aws": {
            "Timestamp": int(time.time() * 1000),
            "CloudWatchMetrics": [{"Namespace": ns, "Dimensions": [dim_keys],
                                   "Metrics": [{"Name": name, "Unit": unit}]}],
        },
        "Environment": env("ENVIRONMENT", "dev"),
        name: value,
    }
    doc.update(dims)
    print(json.dumps(doc))


# ---------------------------------------------------------------- time / ids
def now_iso():
    return datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")


def new_id():
    return str(uuid.uuid4())


# ---------------------------------------------------------------- audit
def audit(event_type, document_id="", case_id="", actor="system", correlation_id="",
          status="OK", detail=None):
    """Append one audit event (JSON line) to the audit bucket. Never raises."""
    ts = datetime.now(timezone.utc)
    record = {
        "event_time": ts.strftime("%Y-%m-%dT%H:%M:%S.%fZ"),
        "event_type": event_type,
        "document_id": document_id or "",
        "case_id": case_id or "",
        "actor": actor or "system",
        "correlation_id": correlation_id or "",
        "status": status,
        "detail": json.dumps(detail or {}, default=str, sort_keys=True),
    }
    key = f"audit/dt={ts.strftime('%Y-%m-%d')}/{ts.strftime('%H%M%S')}-{uuid.uuid4().hex}.json"
    try:
        client("s3").put_object(Bucket=env("BUCKET_AUDIT"), Key=key,
                                Body=(json.dumps(record) + "\n").encode(),
                                ContentType="application/json")
    except Exception as exc:  # audit failure must be visible but must not hide the primary outcome
        log("audit_write_failed", error_code=type(exc).__name__, document_id=document_id)
        metric("AuditWriteFailures")


# ---------------------------------------------------------------- dynamo
def to_native(obj):
    if isinstance(obj, Decimal):
        return int(obj) if obj == obj.to_integral_value() else float(obj)
    if isinstance(obj, dict):
        return {k: to_native(v) for k, v in obj.items()}
    if isinstance(obj, (list, tuple, set)):
        return [to_native(v) for v in obj]
    return obj


def to_ddb(obj):
    if isinstance(obj, float):
        return Decimal(str(round(obj, 6)))
    if isinstance(obj, dict):
        return {k: to_ddb(v) for k, v in obj.items() if v is not None}
    if isinstance(obj, (list, tuple)):
        return [to_ddb(v) for v in obj]
    return obj


def get_document(document_id):
    return to_native(table("TABLE_DOCUMENTS").get_item(Key={"document_id": document_id}).get("Item"))


def get_case(case_id):
    if not case_id:
        return None
    return to_native(table("TABLE_CASES").get_item(Key={"case_id": case_id}).get("Item"))


def update_document(document_id, fields, condition=None, names=None, values=None):
    """SET the given fields on a document item (None values are removed)."""
    sets, removes, n, v = [], [], dict(names or {}), dict(values or {})
    for i, (k, val) in enumerate(fields.items()):
        n[f"#f{i}"] = k
        if val is None:
            removes.append(f"#f{i}")
        else:
            v[f":v{i}"] = to_ddb(val)
            sets.append(f"#f{i} = :v{i}")
    expr = ""
    if sets:
        expr += "SET " + ", ".join(sets)
    if removes:
        expr += " REMOVE " + ", ".join(removes)
    kwargs = {"Key": {"document_id": document_id}, "UpdateExpression": expr.strip(),
              "ExpressionAttributeNames": n}
    if v:
        kwargs["ExpressionAttributeValues"] = v
    if condition:
        kwargs["ConditionExpression"] = condition
    return table("TABLE_DOCUMENTS").update_item(**kwargs)


# ---------------------------------------------------------------- authz
LEVELS = {"STANDARD": 0, "CONFIDENTIAL": 1, "PRIVILEGED": 2, "RESTRICTED": 3}
GROUP_CLEARANCE = {"paralegal": 1, "reviewer": 1, "attorney": 2, "records-manager": 2, "admin": 3}
UPLOAD_GROUPS = {"attorney", "paralegal", "records-manager", "admin"}
REVIEW_GROUPS = {"reviewer", "attorney", "records-manager", "admin"}
HOLD_GROUPS = {"attorney", "records-manager", "admin"}


class Forbidden(Exception):
    pass


class NotFound(Exception):
    pass


class BadRequest(Exception):
    pass


def claims_from(event):
    return (((event.get("requestContext") or {}).get("authorizer") or {}).get("jwt") or {}).get("claims") or {}


def parse_groups(raw):
    if raw is None:
        return set()
    if isinstance(raw, list):
        return {str(g) for g in raw}
    s = str(raw).strip().strip("[]")
    return {g for g in re.split(r"[,\s]+", s) if g}


class Principal:
    def __init__(self, claims):
        self.sub = claims.get("sub", "")
        self.tenant_id = claims.get("custom:tenant_id", "")
        self.groups = parse_groups(claims.get("cognito:groups"))
        self.clearance = max([GROUP_CLEARANCE.get(g, 0) for g in self.groups] or [0])
        if not self.sub or not self.tenant_id:
            raise Forbidden("missing identity claims")

    def require_any(self, allowed):
        if not (self.groups & set(allowed)):
            raise Forbidden("role not permitted")

    @property
    def privileged_admin(self):
        return bool(self.groups & {"admin", "records-manager"})


def can_see_case(principal, case):
    """Tenant isolation + optional case membership list."""
    if not case or case.get("tenant_id") != principal.tenant_id:
        return False
    members = case.get("members")
    if members and not principal.privileged_admin:
        return principal.sub in members
    return True


def can_see_document(principal, doc, case):
    if not doc or doc.get("tenant_id") != principal.tenant_id:
        return False
    if LEVELS.get(doc.get("confidentiality", "CONFIDENTIAL"), 1) > principal.clearance:
        return False
    return can_see_case(principal, case) if doc.get("case_id") else True


def response(status, body=None, headers=None):
    h = {"content-type": "application/json", "cache-control": "no-store"}
    h.update(headers or {})
    return {"statusCode": status, "headers": h, "body": json.dumps(body if body is not None else {}, default=str)}


def parse_body(event):
    raw = event.get("body") or "{}"
    if event.get("isBase64Encoded"):
        raw = base64.b64decode(raw).decode()
    try:
        data = json.loads(raw)
    except ValueError:
        raise BadRequest("invalid JSON")
    if not isinstance(data, dict):
        raise BadRequest("body must be an object")
    return data


def api_handler(fn):
    """Maps domain exceptions to HTTP codes. 404 is used for cross-tenant access to avoid enumeration."""
    def wrapper(event, context):
        try:
            return fn(event, context)
        except Forbidden as exc:
            log("forbidden", error_code="Forbidden")
            return response(403, {"error": "forbidden"})
        except NotFound:
            return response(404, {"error": "not_found"})
        except BadRequest as exc:
            return response(400, {"error": "bad_request", "message": str(exc)})
        except Exception as exc:  # no internal detail to the caller
            log("unhandled", error_code=type(exc).__name__)
            metric("ApiUnhandledErrors")
            return response(500, {"error": "internal_error"})
    wrapper.__name__ = fn.__name__
    return wrapper


# ---------------------------------------------------------------- misc
_SAFE = re.compile(r"[^A-Za-z0-9._-]+")


def safe_filename(name):
    base = os.path.basename(name or "document")
    base = _SAFE.sub("_", base).strip("._") or "document"
    return base[:120]


def extension(name):
    return os.path.splitext(name or "")[1].lstrip(".").lower()


def b64e(obj):
    return base64.urlsafe_b64encode(json.dumps(obj, default=str).encode()).decode()


def b64d(token):
    try:
        return json.loads(base64.urlsafe_b64decode(token.encode()))
    except Exception:
        raise BadRequest("invalid token")


def put_event(detail_type, detail):
    client("events").put_events(Entries=[{
        "Source": "doculaw.documents",
        "DetailType": detail_type,
        "Detail": json.dumps(detail, default=str),
        "EventBusName": env("EVENT_BUS_NAME"),
    }])


def opensearch(method, path, body=None):
    """SigV4-signed call to OpenSearch (no third-party libs)."""
    import urllib.request
    from botocore.auth import SigV4Auth
    from botocore.awsrequest import AWSRequest

    endpoint = env("OPENSEARCH_ENDPOINT")
    if not endpoint:
        raise RuntimeError("search_disabled")
    data = json.dumps(body).encode() if body is not None else None
    req = AWSRequest(method=method, url=endpoint + path, data=data,
                     headers={"Content-Type": "application/json"})
    creds = boto3.Session().get_credentials().get_frozen_credentials()
    SigV4Auth(creds, "es", env("OPENSEARCH_REGION", PRIMARY_REGION)).add_auth(req)
    r = urllib.request.Request(req.url, data=data, method=method, headers=dict(req.headers.items()))
    try:
        with urllib.request.urlopen(r, timeout=15) as resp:
            return resp.status, json.loads(resp.read() or b"{}")
    except urllib.error.HTTPError as e:
        return e.code, json.loads(e.read() or b"{}")
