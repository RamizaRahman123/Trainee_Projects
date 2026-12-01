###############################################################################
# backend-example.tf
# Remote state in an S3 bucket.
#
# Terraform does NOT allow variables inside a backend block, so to avoid
# hard-coding anything here we use PARTIAL backend configuration: the block
# below is intentionally empty and the real values (bucket, key, region,
# encryption, locking) are supplied per environment at init time:
#
#   terraform init -backend-config=envs/dev.s3.tfbackend
#   terraform init -reconfigure -backend-config=envs/staging.s3.tfbackend
#   terraform init -reconfigure -backend-config=envs/prod.s3.tfbackend
#
# Each environment uses a different state "key", so dev, staging and prod
# never share a state file even though they share one codebase.
#
# Locking: use_lockfile = true (set in the .tfbackend files) enables native
# S3 state locking (Terraform >= 1.10). Terraform writes a <key>.tflock object
# next to the state file, so no DynamoDB lock table is needed.
#
# The state bucket itself must exist BEFORE terraform init. It is created once
# with the AWS CLI (see README "Step 4") and is NOT managed by this project,
# because a configuration cannot safely manage the bucket holding its own state.
###############################################################################

terraform {
  backend "s3" {}
}
