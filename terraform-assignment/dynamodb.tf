###############################################################################
# dynamodb.tf
# Config/metadata demo table, PAY_PER_REQUEST billing (no idle cost).
#
# Same two-variant pattern as s3.tf so that prevent_destroy is driven by
# var.prevent_destroy. Both variants are also guarded by var.enable_dynamodb,
# so zero tables are created when DynamoDB is disabled.
###############################################################################

resource "aws_dynamodb_table" "config" {
  count = var.enable_dynamodb && !var.prevent_destroy ? 1 : 0

  name                        = local.names.config_table
  billing_mode                = "PAY_PER_REQUEST"
  hash_key                    = var.dynamodb_hash_key
  deletion_protection_enabled = var.prevent_destroy

  attribute {
    name = var.dynamodb_hash_key
    type = "S"
  }

  point_in_time_recovery {
    enabled = local.dynamodb_pitr_enabled
  }

  tags = {
    Name = local.names.config_table
  }
}

resource "aws_dynamodb_table" "config_protected" {
  count = var.enable_dynamodb && var.prevent_destroy ? 1 : 0

  name                        = local.names.config_table
  billing_mode                = "PAY_PER_REQUEST"
  hash_key                    = var.dynamodb_hash_key
  deletion_protection_enabled = var.prevent_destroy

  attribute {
    name = var.dynamodb_hash_key
    type = "S"
  }

  point_in_time_recovery {
    enabled = local.dynamodb_pitr_enabled
  }

  tags = {
    Name = local.names.config_table
  }

  lifecycle {
    prevent_destroy = true
  }
}
