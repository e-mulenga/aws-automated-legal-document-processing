#!/usr/bin/env python3
"""Generate architecture/diagrams/*.png (pip install diagrams; needs graphviz `dot`),
plus draw.io (.drawio) and Mermaid (.mmd) sources.

Colour convention in every diagram:
  blue   = consumed from the AWS Enterprise Landing Zone (read via remote state, never recreated)
  amber  = created by this repository
Diagrams show the INTENDED design. Nothing here claims a deployed environment.
"""
import os
from diagrams import Diagram, Cluster, Edge
from diagrams.aws.compute import Lambda
from diagrams.aws.integration import StepFunctions, Eventbridge, SNS, SQS
from diagrams.aws.network import APIGateway, VPC
from diagrams.aws.security import KMS, Cognito, Guardduty as GuardDuty, SecurityHub, IAM, SecretsManager
from diagrams.aws.management import Cloudtrail, Config, Cloudwatch
from diagrams.aws.storage import S3, Backup
from diagrams.aws.database import Dynamodb
from diagrams.aws.ml import Textract, Comprehend
from diagrams.aws.analytics import Athena, Glue
from diagrams.aws.general import Users

try:
    from diagrams.aws.analytics import AmazonOpensearchService as OpenSearch
except ImportError:  # older diagrams versions
    from diagrams.aws.analytics import ElasticsearchService as OpenSearch

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")
OUT = os.path.join(ROOT, "architecture", "diagrams")
os.makedirs(OUT, exist_ok=True)
LZ = {"bgcolor": "#E8F0FE", "pencolor": "#1A73E8", "style": "rounded", "fontsize": "13"}
NEW = {"bgcolor": "#FFF4E0", "pencolor": "#FF9900", "style": "rounded", "fontsize": "13"}
G = {"fontsize": "20", "pad": "0.5", "nodesep": "0.6", "ranksep": "0.9"}


def d(name, title, direction="LR"):
    return Diagram(title, filename=os.path.join(OUT, name), show=False, direction=direction, graph_attr=G, outformat="png")


with d("high-level-architecture", "DocuLaw — Executive Architecture (design)"):
    users = Users("Attorneys, paralegals,\nreviewers")
    with Cluster("Landing Zone (consumed)", graph_attr=LZ):
        lz = SecurityHub("Org governance,\nKMS strategy, central logs,\nregional networking")
    with Cluster("af-south-1 workload (created)", graph_attr=NEW):
        api = APIGateway("HTTP API + JWT")
        wf = StepFunctions("Document workflow")
        store = S3("Document buckets")
        meta = Dynamodb("Metadata")
        search = OpenSearch("Search (optional)")
    users >> api >> wf >> store
    wf >> meta
    wf >> search
    lz - Edge(style="dotted") - store

with d("processing-workflow", "End-to-end document lifecycle"):
    with Cluster("Created by this repo", graph_attr=NEW):
        up = Lambda("Upload URL")
        intake = S3("intake")
        q = SQS("ingest queue")
        sf = StepFunctions("workflow")
        steps = [Lambda("validate"), GuardDuty("malware scan"), Lambda("register /\nduplicate check"),
                 Textract("extract"), Lambda("classify"), Lambda("validate\nmetadata")]
        rev = SQS("human review\n(if needed)")
        fin = Lambda("finalize")
        out = S3("validated / processed\n/ legal-hold")
        idx = OpenSearch("index")
    up >> intake >> q >> sf
    prev = sf
    for s in steps:
        prev >> s
        prev = s
    prev >> rev >> fin >> out
    fin >> idx

with d("document-ingestion-flow", "Secure upload and validation"):
    u = Users("Authenticated user")
    with Cluster("Created", graph_attr=NEW):
        c = Cognito("Cognito JWT\n(MFA, tenant claim)")
        a = APIGateway("POST /uploads")
        l = Lambda("authorise tenant +\ncase + role")
        s = S3("intake\n(presigned POST,\nsize-limited)")
        v = Lambda("validate: type,\nsize, magic bytes,\nencrypted PDF")
        q = S3("quarantine")
    u >> c >> a >> l >> s >> v
    v >> Edge(label="rejected", color="red") >> q

with d("malware-quarantine", "Malware scanning and quarantine"):
    with Cluster("Created", graph_attr=NEW):
        i = S3("intake")
        g = GuardDuty("GuardDuty Malware\nProtection for S3")
        ch = Lambda("check scan status")
        qr = S3("quarantine")
        al = SNS("security topic")
        ok = Lambda("register")
    i >> g >> ch
    ch >> Edge(label="NO_THREATS_FOUND") >> ok
    ch >> Edge(label="THREATS / unscanned", color="red") >> qr
    qr >> al

with d("duplicate-detection", "Duplicate and version detection"):
    with Cluster("Created", graph_attr=NEW):
        r = Lambda("register_document")
        t = Dynamodb("checksum_index\n(tenant+SHA-256)")
        ex = Lambda("EXACT_DUPLICATE\n(same case)")
        nv = Lambda("NEW_VERSION\n(same case + name)")
        new = Lambda("NEW")
    r >> t
    t >> ex
    t >> nv
    t >> new

with d("textract-flow", "Asynchronous Textract flow"):
    with Cluster("af-south-1 (created)", graph_attr=NEW):
        st = Lambda("textract_start\n(stores task token)")
        sf = StepFunctions("waitForTaskToken")
        cb = Lambda("textract_complete")
        pp = Lambda("extraction_postprocess")
        pr = S3("processed")
        tb = Dynamodb("documents")
    with Cluster("Textract region (created; residency approval gate)", graph_attr=NEW):
        sg = S3("staging (1-day expiry)")
        tx = Textract("StartDocumentAnalysis")
        sn = SNS("AmazonTextract topic")
    sf >> st >> sg >> tx >> sn >> cb
    st >> tb
    cb >> Edge(label="SendTaskSuccess") >> sf
    sf >> pp >> pr

with d("classification-flow", "Classification and metadata validation"):
    with Cluster("Created", graph_attr=NEW):
        t = S3("extracted text")
        rules = Lambda("rules engine\n(heuristic score)")
        opt = Comprehend("Comprehend / Bedrock\n(optional)")
        vm = Lambda("validate_metadata")
        hr = SQS("human review")
        ai = Lambda("associate case")
    t >> rules
    rules >> Edge(style="dashed", label="low score") >> opt
    rules >> vm
    opt >> vm
    vm >> Edge(label="reasons present", color="red") >> hr
    vm >> Edge(label="clean") >> ai

with d("human-review-flow", "Human review workflow"):
    with Cluster("Created", graph_attr=NEW):
        sf = StepFunctions("waitForTaskToken\n(max age)")
        rq = SQS("review queue")
        ri = Lambda("review_intake")
        tb = Dynamodb("review_tasks")
        api = Lambda("review_api\nclaim / decide\n(uploader != reviewer)")
        esc = Lambda("escalation\nrate(15 min)")
        al = SNS("alerts")
    sf >> rq >> ri >> tb
    api >> tb
    api >> Edge(label="SendTaskSuccess") >> sf
    esc >> tb
    esc >> al

with d("search-architecture", "Search and retrieval (authorisation in query)"):
    u = Users("User")
    with Cluster("Created", graph_attr=NEW):
        a = APIGateway("POST /search")
        s = Lambda("search_api:\ntenant + clearance +\ncase filter")
        os_ = OpenSearch("OpenSearch\n(optional)")
        dd = Dynamodb("metadata indexes")
        dl = Lambda("download_api\n(short-lived URL)")
        b = S3("validated / processed")
    u >> a >> s
    s >> os_
    s >> dd
    u >> dl >> b

with d("security-boundaries", "Security controls and audit"):
    with Cluster("Landing Zone (consumed)", graph_attr=LZ):
        k = KMS("KMS (prod CMK /\ndev AWS-managed)")
        ct = Cloudtrail("CloudTrail")
        cf = Config("Config")
        sh = SecurityHub("Security Hub")
    with Cluster("Created", graph_attr=NEW):
        iam = IAM("1 role per Lambda")
        au = S3("audit bucket\n(no-delete policy,\noptional Object Lock)")
        gl = Glue("Glue table")
        at = Athena("Athena queries")
        cw = Cloudwatch("alarms + dashboard")
        bk = Backup("AWS Backup")
    iam >> au >> gl >> at
    k - Edge(style="dotted") - au
    ct - Edge(style="dotted") - au
    cw >> SNS("alerts")
    bk - Edge(style="dotted") - au

with d("landing-zone-dependency", "Landing Zone dependency map"):
    with Cluster("Landing Zone (CONSUMED via terraform_remote_state)", graph_attr=LZ):
        net = VPC("regional networks")
        kms = KMS("KMS strategy +\nshared keys")
        org = SecurityHub("organization metadata")
        logs = S3("central log buckets\n(us-east-1)")
        mon = SNS("monitoring topic")
    with Cluster("This repo (CREATED)", graph_attr=NEW):
        w = Lambda("workload functions")
        b = S3("workload buckets")
        t = Dynamodb("workload tables")
        sf = StepFunctions("workflow")
    kms >> b
    kms >> t
    net >> Edge(style="dashed", label="only if OpenSearch VPC mode") >> w
    org >> Edge(style="dotted") >> sf
    logs >> Edge(style="dotted", label="delivery needs bucket-policy\nchange in LZ (documented)") >> b


with d("observability-architecture", "Monitoring and observability"):
    with Cluster("Created", graph_attr=NEW):
        fns = Lambda("Lambdas (JSON logs,\nEMF metrics, X-Ray)")
        sfn = StepFunctions("Step Functions\n(logging, no exec data)")
        q = SQS("queues + DLQs")
        cw = Cloudwatch("dashboard + alarms")
        al = SNS("workload alerts topic")
        at = Athena("audit queries")
    with Cluster("Landing Zone (consumed, owner of central logging)", graph_attr=LZ):
        ct = Cloudtrail("CloudTrail")
        sh = SecurityHub("Security Hub")
    fns >> cw
    sfn >> cw
    q >> cw
    cw >> al
    fns >> Edge(label="audit JSON") >> at
    ct - Edge(style="dotted") - sh

with d("disaster-recovery-architecture", "Disaster recovery (design: warm data, cold compute)"):
    with Cluster("af-south-1 PRIMARY (AZ a/b/c managed services)", graph_attr=NEW):
        pb = S3("document buckets\n(versioned)")
        pt = Dynamodb("tables + PITR")
        pbk = Backup("AWS Backup vault")
    with Cluster("eu-west-1 DR (optional flags)", graph_attr=NEW):
        db = S3("replica buckets\n(CRR + RTC, CMK required)")
        dbk = Backup("copy vault")
    with Cluster("Landing Zone (consumed)", graph_attr=LZ):
        rk = KMS("replica keys\n(must be exported by LZ)")
    pb >> Edge(label="async replication") >> db
    pbk >> Edge(label="cross-region copy") >> dbk
    rk - Edge(style="dotted") - db
    pt >> pbk

# ---------------------------------------------------------------- draw.io + Mermaid
def drawio(path, title, nodes, edges):
    cells, y = [], 0
    ids = {}
    for i, (label, colour) in enumerate(nodes, 2):
        ids[label] = str(i)
        cells.append(f'<mxCell id="{i}" value="{label}" style="rounded=1;whiteSpace=wrap;html=1;fillColor={colour};strokeColor=#555555;" vertex="1" parent="1"><mxGeometry x="{40 + (i - 2) % 4 * 200}" y="{40 + (i - 2) // 4 * 110}" width="160" height="70" as="geometry"/></mxCell>')
    for j, (a, b) in enumerate(edges, 100):
        cells.append(f'<mxCell id="{j}" style="endArrow=classic;html=1;" edge="1" parent="1" source="{ids[a]}" target="{ids[b]}"><mxGeometry relative="1" as="geometry"/></mxCell>')
    xml = ('<mxfile host="app.diagrams.net"><diagram name="%s"><mxGraphModel><root><mxCell id="0"/><mxCell id="1" parent="0"/>%s</root></mxGraphModel></diagram></mxfile>'
           % (title, "".join(cells)))
    open(path, "w").write(xml)


A, B = "#FFF4E0", "#E8F0FE"
DRAW = os.path.join(ROOT, "architecture", "drawio")
os.makedirs(DRAW, exist_ok=True)
drawio(f"{DRAW}/document-processing.drawio", "Lifecycle",
       [("Upload", A), ("Validate", A), ("Malware scan", A), ("Register / duplicate", A), ("Textract", A), ("Classify", A), ("Review", A), ("Finalize + index", A)],
       [("Upload", "Validate"), ("Validate", "Malware scan"), ("Malware scan", "Register / duplicate"), ("Register / duplicate", "Textract"),
        ("Textract", "Classify"), ("Classify", "Review"), ("Review", "Finalize + index")])
drawio(f"{DRAW}/high-level-architecture.drawio", "LZ dependency",
       [("LZ networks", B), ("LZ KMS strategy", B), ("LZ central logs", B), ("LZ org metadata", B), ("Workload buckets", A), ("Workload tables", A), ("Workflow", A), ("Search (optional)", A)],
       [("LZ KMS strategy", "Workload buckets"), ("LZ KMS strategy", "Workload tables"), ("LZ networks", "Search (optional)"), ("LZ org metadata", "Workflow")])
drawio(f"{DRAW}/security-boundaries.drawio", "Security",
       [("Cognito JWT", A), ("Tenant/case/clearance checks", A), ("Per-function IAM", A), ("Encrypted storage", A), ("Audit bucket", A), ("Athena", A)],
       [("Cognito JWT", "Tenant/case/clearance checks"), ("Tenant/case/clearance checks", "Per-function IAM"), ("Per-function IAM", "Encrypted storage"), ("Encrypted storage", "Audit bucket"), ("Audit bucket", "Athena")])
drawio(f"{DRAW}/search-architecture.drawio", "Review",
       [("Search API", A), ("JWT claims", A), ("Tenant + clearance + case filter", A), ("OpenSearch (optional)", A), ("DynamoDB indexes", A), ("Authorised results", A)],
       [("Search API", "JWT claims"), ("JWT claims", "Tenant + clearance + case filter"), ("Tenant + clearance + case filter", "OpenSearch (optional)"), ("Tenant + clearance + case filter", "DynamoDB indexes"), ("OpenSearch (optional)", "Authorised results"), ("DynamoDB indexes", "Authorised results")])

MM = os.path.join(ROOT, "architecture", "mermaid")
os.makedirs(MM, exist_ok=True)

def mmd(name, title, body):
    open(f"{MM}/{name}.md", "w").write(f"# {title}\n\nDesign diagram (not evidence of deployment).\n\n```mermaid\n{body.strip()}\n```\n")

mmd("architecture", "High-level architecture", """
flowchart TB
  subgraph LZ[Landing Zone - consumed via remote state]
    K[KMS strategy + shared keys]
    N[Regional networks]
    L[Central log buckets]
    O[Organization metadata]
  end
  subgraph WL[This repo - created]
    API[API Gateway + Cognito] --> WF[Step Functions]
    WF --> B[Workload buckets]
    WF --> T[DynamoDB]
    WF --> S[OpenSearch - optional]
  end
  K --> B
  K --> T
  N -.->|VPC mode only| S
  O -.-> WF
  L -.->|bucket policy change in LZ| B
""")
mmd("document-processing", "Document processing and state transitions", """
flowchart LR
  U[Upload via presigned POST] --> V[Validate type/size/magic]
  V -->|rejected| Q[(Quarantine)]
  V --> M[GuardDuty malware scan]
  M -->|threat / unscanned| Q
  M --> R[Register + duplicate check]
  R -->|exact duplicate| F[Finalize: DUPLICATE]
  R --> T[Textract async - waitForTaskToken]
  T --> C[Classify]
  C --> VM[Validate metadata]
  VM -->|reasons| H[Human review]
  VM -->|clean| A[Associate case]
  H -->|approved| A
  H -->|rejected| F2[Finalize: REJECTED]
  A --> I[Index] --> F3[Finalize: COMPLETED]
  V -. error .-> X[HandleFailure -> failed bucket + alert]
""")
mmd("human-review", "Human review sequence", """
sequenceDiagram
  participant WF as Step Functions
  participant Q as Review queue
  participant RI as review_intake
  participant RV as Reviewer (API)
  WF->>Q: SendMessage(task token)
  Q->>RI: deliver (DLQ after retries)
  RI->>RI: create review task (OPEN)
  RV->>RI: claim (OPEN -> IN_REVIEW)
  RV->>RV: decision (uploader != reviewer)
  RV->>WF: SendTaskSuccess(decision)
""")
mmd("search-flow", "Search and retrieval", """
sequenceDiagram
  participant U as User
  participant A as API Gateway (JWT)
  participant S as search_api
  participant O as OpenSearch (optional)
  participant D as DynamoDB
  U->>A: POST /search
  A->>S: verified claims
  S->>S: tenant + clearance + accessible cases
  alt full text enabled
    S->>O: query with mandatory filters
  else metadata only
    S->>D: indexed query + tenant filter
  end
  S-->>U: authorised items only
""")
mmd("disaster-recovery", "Disaster recovery (design)", """
flowchart LR
  subgraph P[af-south-1 primary]
    B[Versioned buckets] --> BK[AWS Backup vault]
    T[DynamoDB + PITR] --> BK
  end
  subgraph D[eu-west-1 DR - optional flags]
    RB[Replica buckets - CRR + RTC]
    DV[Copy vault]
  end
  B -->|async replication - CMK required| RB
  BK -->|cross-region copy| DV
  KMS[LZ replica keys - must be exported] -.-> RB
""")
print("diagrams written")
