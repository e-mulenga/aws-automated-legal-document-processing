# dev

Purpose: development with **synthetic data only**. Encryption: AWS-managed keys (Landing Zone `key_strategy = aws-managed`). OpenSearch, replication and Object Lock off. Cross-border Textract approval is `true` for synthetic data only.

```bash
terraform init -backend-config=environments/dev/backend.hcl
terraform plan -var-file=environments/dev/terraform.tfvars
```
Notification emails are supplied at apply time (`-var 'notification_emails=["..."]'`); never commit them. Backend key is an assumption.
