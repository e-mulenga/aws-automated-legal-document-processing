"""File validation, malware scan status and quarantine."""
import hashlib
import re
import time

from common import (audit, client, env, extension, log, metric, safe_filename, update_document)

MAGIC = {
    "pdf": [b"%PDF-"], "png": [b"\x89PNG\r\n\x1a\n"], "jpg": [b"\xff\xd8\xff"], "jpeg": [b"\xff\xd8\xff"],
    "tif": [b"II*\x00", b"MM\x00*"], "tiff": [b"II*\x00", b"MM\x00*"],
}
CT = {"pdf": "application/pdf", "png": "image/png", "jpg": "image/jpeg", "jpeg": "image/jpeg",
      "tif": "image/tiff", "tiff": "image/tiff"}


class ValidationRejected(Exception):
    pass


def check_header(ext, head, size, allowed, max_bytes):
    """Pure validation of extension/size/magic bytes. Raises ValidationRejected with a content-free message."""
    if ext not in allowed:
        raise ValidationRejected("EXTENSION_NOT_ALLOWED")
    if size <= 0 or size > max_bytes:
        raise ValidationRejected("SIZE_OUT_OF_RANGE")
    if not any(head.startswith(m) for m in MAGIC[ext]):
        raise ValidationRejected("CONTENT_TYPE_MISMATCH")


def is_encrypted_pdf(sample):
    return bool(re.search(rb"/Encrypt\b", sample))


def validate_upload(event, context):
    bucket, key, doc_id = event["bucket"], event["key"], event["document_id"]
    s3 = client("s3")
    head_obj = s3.head_object(Bucket=bucket, Key=key)
    size = head_obj["ContentLength"]
    ext = extension(key)
    update_document(doc_id, {"processing_status": "VALIDATING"})
    first = s3.get_object(Bucket=bucket, Key=key, Range="bytes=0-15")["Body"].read()
    check_header(ext, first, size, env("ALLOWED_EXTENSIONS").split(","), int(env("MAX_UPLOAD_BYTES")))
    sha, tail = hashlib.sha256(), b""
    body = s3.get_object(Bucket=bucket, Key=key)["Body"]
    for chunk in iter(lambda: body.read(1024 * 1024), b""):
        sha.update(chunk)
        tail = (tail + chunk)[-65536:]
    if ext == "pdf" and is_encrypted_pdf(first + tail):
        raise ValidationRejected("ENCRYPTED_PDF")
    digest = sha.hexdigest()
    update_document(doc_id, {"sha256": digest, "size_bytes": size, "content_type": CT[ext]})
    log("validated", document_id=doc_id, size_bytes=size)
    return {"sha256": digest, "size_bytes": size, "extension": ext, "content_type": CT[ext],
            "version_id": head_obj.get("VersionId")}


def check_scan_status(event, context):
    if env("ENABLE_MALWARE_SCANNING") != "true":
        # Non-production only: documented in docs/malware-scanning.md. Prod preconditions require scanning.
        return {"status": "NO_THREATS_FOUND", "scan_skipped": True}
    tags = client("s3").get_object_tagging(Bucket=event["bucket"], Key=event["key"])["TagSet"]
    status = next((t["Value"] for t in tags if t["Key"] == "GuardDutyMalwareScanStatus"), None)
    if status:
        return {"status": status}
    waited = time.time() - event.get("started_at", time.time())
    if waited > int(env("MALWARE_SCAN_MAX_ATTEMPTS", "30")) * 10:
        return {"status": "TIMEOUT"}
    return {"status": "IN_PROGRESS"}


def quarantine_document(event, context):
    doc_id, reason = event["document_id"], event.get("quarantine_reason", "VALIDATION")
    bucket, key = event["bucket"], event["key"]
    s3 = client("s3")
    dest = f"{event['tenant_id']}/{doc_id}/{reason}/{safe_filename(key.split('/')[-1])}"
    s3.copy_object(Bucket=env("BUCKET_QUARANTINE"), Key=dest, CopySource={"Bucket": bucket, "Key": key})
    s3.delete_object(Bucket=bucket, Key=key)
    update_document(doc_id, {"processing_status": "QUARANTINED", "quarantine_reason": reason})
    client("sns").publish(TopicArn=env("TOPIC_SECURITY"), Subject="DocuLaw upload quarantined",
                          Message=f"document_id={doc_id} reason={reason} correlation_id={event.get('correlation_id', '')}")
    audit("DOCUMENT_QUARANTINED", doc_id, "", "system", event.get("correlation_id", ""), "QUARANTINED",
          {"reason": reason})
    metric("DocumentsQuarantined")
    return {"quarantined": True, "reason": reason}
