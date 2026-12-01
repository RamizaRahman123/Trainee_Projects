###############################################################################
# versions.tf
# Pins the Terraform CLI and AWS provider versions.
# Terraform >= 1.10 is required because:
#   - variable validation blocks reference OTHER variables (needs >= 1.9)
#   - the S3 backend uses native S3 state locking (use_lockfile, needs >= 1.10)
###############################################################################

terraform {
  required_version = ">= 1.10.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.80"
    }
  }
}
