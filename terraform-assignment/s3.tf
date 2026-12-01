###############################################################################
# s3.tf
# Application artifact/config bucket.
#
# Why two bucket resources?
#   Terraform's lifecycle { prevent_destroy } only accepts a literal true/false,
#   never a variable. To make prevent_destroy controllable from tfvars, the
#   bucket is declared twice and exactly ONE of them is created via count:
#     - aws_s3_bucket.app_protected  -> prevent_destroy = true  (prod)
#     - aws_s3_bucket.app            -> no protection          (dev/staging)
#   Every other resource uses local.app_bucket_id, so it does not care which
#   variant exists.
###############################################################################

resource "aws_s3_bucket" "app" {
  count = var.prevent_destroy ? 0 : 1

  bucket        = local.names.app_bucket
  force_destroy = local.s3_force_destroy

  tags = {
    Name = local.names.app_bucket
  }

  lifecycle {
    precondition {
      condition     = length(local.names.app_bucket) <= 63
      error_message = "Computed S3 bucket name exceeds 63 characters."
    }
  }
}

resource "aws_s3_bucket" "app_protected" {
  count = var.prevent_destroy ? 1 : 0

  bucket        = local.names.app_bucket
  force_destroy = local.s3_force_destroy

  tags = {
    Name = local.names.app_bucket
  }

  lifecycle {
    prevent_destroy = true

    precondition {
      condition     = length(local.names.app_bucket) <= 63
      error_message = "Computed S3 bucket name exceeds 63 characters."
    }
  }
}

# Disable ACLs; the bucket owner owns every object.
resource "aws_s3_bucket_ownership_controls" "app" {
  bucket = local.app_bucket_id

  rule {
    object_ownership = "BucketOwnerEnforced"
  }
}

# Block every form of public access.
resource "aws_s3_bucket_public_access_block" "app" {
  bucket = local.app_bucket_id

  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

# Free SSE-S3 encryption at rest.
resource "aws_s3_bucket_server_side_encryption_configuration" "app" {
  bucket = local.app_bucket_id

  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

# Versioning: Enabled in staging/prod, Disabled in dev (ternary in locals).
resource "aws_s3_bucket_versioning" "app" {
  bucket = local.app_bucket_id

  versioning_configuration {
    status = local.s3_versioning_status
  }
}

# Optional lifecycle rule, built with dynamic blocks.
resource "aws_s3_bucket_lifecycle_configuration" "app" {
  count = var.enable_lifecycle_rule ? 1 : 0

  bucket = local.app_bucket_id

  dynamic "rule" {
    for_each = local.s3_lifecycle_rules

    content {
      id     = rule.value.id
      status = "Enabled"

      # Empty filter = rule applies to every object in the bucket.
      filter {}

      expiration {
        days = rule.value.expiration_days
      }

      # Nested dynamic block: only rendered when versioning is enabled.
      dynamic "noncurrent_version_expiration" {
        for_each = local.noncurrent_expirations

        content {
          noncurrent_days = noncurrent_version_expiration.value
        }
      }
    }
  }

  depends_on = [aws_s3_bucket_versioning.app]
}
