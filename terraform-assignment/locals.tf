###############################################################################
# locals.tf
# All naming, tags and derived settings are computed here. No .tf file
# contains an environment-specific name.
#
# Naming pattern:
#   <company>-<project>-<name>-<id>-<env-short>-<resource>-<region-short>
# Example (dev):
#   bjit-tfassign-ramiza-30254-dev-app-bucket-use1
###############################################################################

locals {
  #----------------------------------------------------------------------------
  # Short-name lookups (required by the assignment)
  #----------------------------------------------------------------------------
  env_short = {
    dev     = "dev"
    staging = "stg"
    prod    = "prd"
  }

  region_short = {
    us-east-1 = "use1"
    us-east-2 = "use2"
    us-west-2 = "usw2"
  }

  env_code    = local.env_short[var.environment]
  region_code = local.region_short[var.aws_region]
  is_prod     = var.environment == "prod"

  #----------------------------------------------------------------------------
  # Naming
  #----------------------------------------------------------------------------
  name_prefix = "${var.company}-${var.project}-${var.owner_name}-${var.owner_id}-${local.env_code}"

  names = {
    app_bucket       = "${local.name_prefix}-app-bucket-${local.region_code}"
    config_table     = "${local.name_prefix}-config-table-${local.region_code}"
    app_role         = "${local.name_prefix}-app-role-${local.region_code}"
    app_policy       = "${local.name_prefix}-app-policy-${local.region_code}"
    instance_profile = "${local.name_prefix}-app-profile-${local.region_code}"
    app_sg           = "${local.name_prefix}-app-sg-${local.region_code}"
    ec2_test         = "${local.name_prefix}-test-ec2-${local.region_code}"
  }

  # SSM hierarchy root, e.g. /bjit-tfassign-ramiza-30254-dev-use1/app_name
  ssm_path_prefix = "/${local.name_prefix}-${local.region_code}"

  # Log group name builder, e.g. bjit-tfassign-ramiza-30254-dev-app-logs-use1
  log_group_names = {
    for k, v in var.log_groups : k => "${local.name_prefix}-${k}-logs-${local.region_code}"
  }

  #----------------------------------------------------------------------------
  # Tags (applied to everything through provider default_tags)
  #----------------------------------------------------------------------------
  common_tags = merge(
    var.tags,
    {
      Environment = var.environment
      Company     = var.company
      Project     = var.project
      OwnerId     = var.owner_id
      NamePrefix  = local.name_prefix
      Region      = var.aws_region
      Criticality = local.is_prod ? "high" : (var.environment == "staging" ? "medium" : "low")
    }
  )

  #----------------------------------------------------------------------------
  # Derived settings (ternary logic)
  #----------------------------------------------------------------------------
  s3_versioning_status   = var.enable_versioning ? "Enabled" : "Disabled"
  s3_force_destroy       = !var.prevent_destroy
  dynamodb_pitr_enabled  = local.is_prod
  create_ec2_profile     = var.enable_iam_role && var.enable_ec2_test_instance
  sg_ingress_rules       = length(var.allowed_cidr_blocks) > 0 ? var.ingress_rules : {}
  vpc_id                 = var.vpc_id != null ? var.vpc_id : one(data.aws_vpc.default[*].id)
  noncurrent_expirations = var.enable_versioning ? [var.noncurrent_version_expiration_days] : []

  # Rules fed into the S3 lifecycle dynamic block.
  s3_lifecycle_rules = var.enable_lifecycle_rule ? [
    {
      id              = "${local.env_code}-expire-objects"
      expiration_days = var.lifecycle_expiration_days
    }
  ] : []

  #----------------------------------------------------------------------------
  # Safe references to resources that exist in two variants
  # (protected / unprotected, see s3.tf and dynamodb.tf). one() returns null
  # when the list is empty, so these never fail when a resource is disabled.
  #----------------------------------------------------------------------------
  app_bucket_id   = one(concat(aws_s3_bucket.app_protected[*].id, aws_s3_bucket.app[*].id))
  app_bucket_arn  = one(concat(aws_s3_bucket.app_protected[*].arn, aws_s3_bucket.app[*].arn))
  app_bucket_name = one(concat(aws_s3_bucket.app_protected[*].bucket, aws_s3_bucket.app[*].bucket))

  dynamodb_table_name = one(concat(aws_dynamodb_table.config_protected[*].name, aws_dynamodb_table.config[*].name))
  dynamodb_table_arn  = one(concat(aws_dynamodb_table.config_protected[*].arn, aws_dynamodb_table.config[*].arn))

  #----------------------------------------------------------------------------
  # IAM policy statements, built conditionally and rendered with a dynamic
  # block in iam.tf. A statement only appears if its resource is enabled.
  #----------------------------------------------------------------------------
  iam_statements = concat(
    [
      {
        sid       = "S3ListAppBucket"
        actions   = ["s3:ListBucket"]
        resources = [local.app_bucket_arn]
      },
      {
        sid       = "S3ObjectAccessAppBucket"
        actions   = ["s3:GetObject", "s3:PutObject", "s3:DeleteObject"]
        resources = ["${local.app_bucket_arn}/*"]
      }
    ],
    var.enable_dynamodb ? [
      {
        sid       = "DynamoDBConfigTableAccess"
        actions   = ["dynamodb:GetItem", "dynamodb:PutItem", "dynamodb:UpdateItem", "dynamodb:DeleteItem", "dynamodb:Query"]
        resources = [local.dynamodb_table_arn]
      }
    ] : [],
    var.enable_ssm_parameters && length(var.ssm_parameters) > 0 ? [
      {
        sid     = "SSMReadAppParameters"
        actions = ["ssm:GetParameter", "ssm:GetParameters", "ssm:GetParametersByPath"]
        resources = [
          "arn:${data.aws_partition.current.partition}:ssm:${var.aws_region}:${data.aws_caller_identity.current.account_id}:parameter${local.ssm_path_prefix}/*"
        ]
      }
    ] : [],
    var.enable_cloudwatch_logs && length(var.log_groups) > 0 ? [
      {
        sid       = "CloudWatchLogsWrite"
        actions   = ["logs:CreateLogStream", "logs:PutLogEvents"]
        resources = [for lg in aws_cloudwatch_log_group.app : "${lg.arn}:*"]
      }
    ] : []
  )
}
