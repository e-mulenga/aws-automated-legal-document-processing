"""Textract asynchronous extraction: start, completion callback, post-processing."""
import json
import time

from boto3.dynamodb.conditions import Key

from common import (client, env, log, metric, safe_filename, table, to_native, update_document, get_document,
                    audit)

TX_REGION = None


def _tx_region():
    return env("TEXTRACT_REGION", env("PRIMARY_REGION"))


def textract_start(event, context):
    state, token = event["input"], event["task_token"]
    doc_id = state["document_id"]
    vkey = state["registration"]["out"]["validated_key"]
    fname = safe_filename(vkey.split("/")[-1])
    staging_key = f"input/{doc_id}/{fname}"
    region = _tx_region()
    # Textract needs the object in the SAME region as the API call: copy to the staging bucket.
    client("s3", region).copy_object(Bucket=env("BUCKET_TEXTRACT_STAGING"), Key=staging_key,
                                     CopySource={"Bucket": env("BUCKET_VALIDATED"), "Key": vkey})
    # Persist the token BEFORE starting the job so the SNS callback can never race it.
    update_document(doc_id, {"task_token": token, "processing_status": "EXTRACTING"})
    resp = client("textract", region).start_document_analysis(
        DocumentLocation={"S3Object": {"Bucket": env("BUCKET_TEXTRACT_STAGING"), "Name": staging_key}},
        FeatureTypes=[f for f in env("TEXTRACT_FEATURES").split(",") if f] or ["TABLES"],
        ClientRequestToken=doc_id,
        JobTag=doc_id.replace("-", "")[:64],
        NotificationChannel={"SNSTopicArn": env("TEXTRACT_SNS_TOPIC_ARN"), "RoleArn": env("TEXTRACT_ROLE_ARN")},
        OutputConfig={"S3Bucket": env("BUCKET_TEXTRACT_STAGING"), "S3Prefix": f"results/{doc_id}"})
    update_document(doc_id, {"textract_job_id": resp["JobId"]})
    log("textract_started", document_id=doc_id, job_id=resp["JobId"])
    metric("TextractJobsStarted")


def textract_complete(event, context):
    """SNS -> look up the document by job id -> release the Step Functions task token."""
    from botocore.exceptions import ClientError
    sfn = client("stepfunctions")  # primary region (state machine lives there)
    for rec in event.get("Records", []):
        msg = json.loads(rec["Sns"]["Message"])
        job_id, status = msg["JobId"], msg["Status"]
        items = []
        for attempt in range(5):  # GSI is eventually consistent
            items = table("TABLE_DOCUMENTS").query(IndexName="textract_job_index",
                                                   KeyConditionExpression=Key("textract_job_id").eq(job_id))["Items"]
            if items:
                break
            time.sleep(2 ** attempt * 0.5)
        if not items:
            log("job_without_document", job_id=job_id)
            raise RuntimeError("UNKNOWN_JOB")  # SNS retries / DLQ
        doc = to_native(get_document(items[0]["document_id"]))
        token = doc.get("task_token")
        if not token:
            log("no_task_token", document_id=doc["document_id"])
            continue
        try:
            if status == "SUCCEEDED":
                sfn.send_task_success(taskToken=token, output=json.dumps({"job_id": job_id, "status": status}))
            else:
                sfn.send_task_failure(taskToken=token, error="TextractFailed", cause=status)
            update_document(doc["document_id"], {"task_token": None})
        except ClientError as e:
            if e.response["Error"]["Code"] in ("TaskDoesNotExist", "TaskTimedOut", "InvalidToken"):
                log("stale_token", document_id=doc["document_id"], error_code=e.response["Error"]["Code"])
            else:
                raise


# --------------------------------------------------------------- parsing (pure)
def parse_blocks(blocks):
    """Textract blocks -> pages of lines, key/value pairs, table count, confidence stats."""
    by_id = {b["Id"]: b for b in blocks}
    pages, confs, tables, kv = {}, [], 0, []
    for b in blocks:
        if b["BlockType"] == "LINE":
            pages.setdefault(b.get("Page", 1), []).append(b["Text"])
            confs.append(b.get("Confidence", 0.0))
        elif b["BlockType"] == "TABLE":
            tables += 1
    def text_of(block):
        out = []
        for rel in block.get("Relationships", []):
            if rel["Type"] == "CHILD":
                out += [by_id[c].get("Text", "") for c in rel["Ids"] if c in by_id and by_id[c]["BlockType"] == "WORD"]
        return " ".join(out)
    for b in blocks:
        if b["BlockType"] == "KEY_VALUE_SET" and "KEY" in b.get("EntityTypes", []):
            val = ""
            for rel in b.get("Relationships", []):
                if rel["Type"] == "VALUE":
                    val = " ".join(text_of(by_id[v]) for v in rel["Ids"] if v in by_id)
            kv.append({"key": text_of(b).strip(": "), "value": val, "confidence": round(b.get("Confidence", 0.0), 1)})
    avg = round(sum(confs) / len(confs), 2) if confs else 0.0
    low = round(sum(1 for c in confs if c < 80) / len(confs), 4) if confs else 1.0
    return {"pages": [{"page": p, "lines": pages[p]} for p in sorted(pages)], "fields": kv, "tables": tables,
            "avg_confidence": avg, "low_confidence_ratio": low, "line_count": len(confs)}


def extraction_postprocess(event, context):
    doc_id, job_id = event["document_id"], event["extraction_job"]["job_id"]
    region = _tx_region()
    s3 = client("s3", region)
    bucket, prefix = env("BUCKET_TEXTRACT_STAGING"), f"results/{doc_id}/{job_id}/"
    blocks, keys = [], []
    for page in s3.get_paginator("list_objects_v2").paginate(Bucket=bucket, Prefix=prefix):
        keys += [o["Key"] for o in page.get("Contents", []) if not o["Key"].endswith(".s3_access_check")]
    keys.sort(key=lambda k: int(k.rsplit("/", 1)[-1]) if k.rsplit("/", 1)[-1].isdigit() else 0)
    for k in keys:
        blocks += json.loads(s3.get_object(Bucket=bucket, Key=k)["Body"].read()).get("Blocks", [])
    parsed = parse_blocks(blocks)
    doc = get_document(doc_id)
    text_key = f"extracted/{doc['tenant_id']}/{doc.get('case_id', 'unassigned')}/{doc_id}/text.json"
    client("s3").put_object(Bucket=env("BUCKET_PROCESSED"), Key=text_key, Body=json.dumps(parsed).encode(),
                            ContentType="application/json")
    for k in keys + [f"input/{doc_id}/{safe_filename(doc.get('original_filename'))}"]:
        s3.delete_object(Bucket=bucket, Key=k)  # staging is transient
    summary = {"pages": len(parsed["pages"]), "tables": parsed["tables"], "avg_confidence": parsed["avg_confidence"],
               "low_confidence_ratio": parsed["low_confidence_ratio"], "line_count": parsed["line_count"]}
    update_document(doc_id, {"processing_status": "CLASSIFYING", "extraction": summary, "text_key": text_key})
    audit("EXTRACTION_COMPLETED", doc_id, doc.get("case_id", ""), "system", event.get("correlation_id", ""), "OK", summary)
    return {"text_key": text_key, **summary}
