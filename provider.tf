# ============================================================
# DocuLaw — Automated Legal Document Processing
# Terraform + provider configuration (no versions.tf by design)
# ============================================================
# Regions (approved set): af-south-1 primary, eu-west-1 DR.
# aws.textract is the region where Amazon Textract (and, if enabled,
# Comprehend) is called. It defaults to eu-west-1 because those services
# are not offered in af-south-1 (verify against the AWS Regional Services
# list before relying on this). Using a different region than primary is
# cross-border processing and requires an explicit approval flag.
# ============================================================

terraform {
  required_version = ">= 1.10.0" # S3 native state locking (use_lockfile)

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = ">= 5.80.0, < 6.0.0" # aws_guardduty_malware_protection_plan
    }
    archive = {
      source  = "hashicorp/archive"
      version = "~> 2.4"
    }
  }

  backend "s3" {} # configured per environment: environments/<env>/backend.hcl
}

provider "aws" {
  region = var.primary_region

  default_tags {
    tags = local.tags
  }
}

provider "aws" {
  alias  = "dr"
  region = var.dr_region

  default_tags {
    tags = local.tags
  }
}

provider "aws" {
  alias  = "textract"
  region = var.textract_region

  default_tags {
    tags = local.tags
  }
}
