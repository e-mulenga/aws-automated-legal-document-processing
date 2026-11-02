data "aws_caller_identity" "current" {}
data "aws_partition" "current" {}

# ============================================================
# AWS Enterprise Landing Zone remote state (read-only)
# ============================================================
data "terraform_remote_state" "landing_zone" {
  backend = "s3"

  config = {
    bucket  = var.landing_zone_state_bucket
    key     = var.landing_zone_state_key
    region  = var.landing_zone_state_region
    encrypt = true
  }
}

# One shared Lambda package for every function in the platform.
data "archive_file" "lambda" {
  type        = "zip"
  source_dir  = "${path.root}/lambda/src"
  output_path = "${path.root}/.build/lambda.zip"
  excludes    = ["__pycache__", "tests"]
}
