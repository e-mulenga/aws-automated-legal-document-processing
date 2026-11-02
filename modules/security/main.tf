# ============================================================
# Module: security — workload secrets
# Landing Zone owns: KMS keys, CloudTrail, AWS Config, GuardDuty detector,
# Security Hub, central log buckets. This module only holds a Secrets Manager
# container for future case-management / e-signature integration credentials.
# No secret VALUE is created or stored in Terraform state.
# ============================================================

resource "aws_secretsmanager_secret" "integrations" {
  name                    = "${var.name_prefix}/integrations/credentials"
  description             = "Reserved for case-management / e-signature integration credentials (value set out-of-band)."
  kms_key_id              = var.kms_key_arn
  recovery_window_in_days = var.environment == "prod" ? 30 : 7
}
