# Workload remote state (assumption: same state bucket as the Landing Zone, separate key).
# Replace with your own bucket/key if different. Initialise with:
#   terraform init -backend-config=environments/stage/backend.tf

terraform {
  required_version = ">=1.0"

  backend "s3" {
    bucket       = "REPLACE-ME-terraform-state-bucket"
    key          = "document-processing/stage/terraform.tfstate"
    region       = "us-east-1"
    encrypt      = true
    use_lockfile = true
  }
}
