###############################################################################
# outputs.tf
# All outputs are SAFE: optional resources return null (or an empty map)
# when disabled instead of failing. one() returns null for an empty list.
###############################################################################

output "environment" {
  description = "Environment that was deployed/planned."
  value       = var.environment
}

output "name_prefix" {
  description = "Computed naming prefix."
  value       = local.name_prefix
}

output "aws_account_id" {
  description = "AWS account ID in use."
  value       = data.aws_caller_identity.current.account_id
}

output "aws_region" {
  description = "AWS region in use."
  value       = var.aws_region
}

output "s3_bucket_name" {
  description = "Application bucket name."
  value       = local.app_bucket_name
}

output "s3_bucket_arn" {
  description = "Application bucket ARN."
  value       = local.app_bucket_arn
}

output "s3_versioning_status" {
  description = "Versioning status of the application bucket."
  value       = local.s3_versioning_status
}

output "s3_lifecycle_rule_id" {
  description = "Lifecycle rule ID, or null when the lifecycle rule is disabled."
  value       = one(local.s3_lifecycle_rules[*].id)
}

output "dynamodb_table_name" {
  description = "DynamoDB table name, or null when disabled."
  value       = local.dynamodb_table_name
}

output "dynamodb_table_arn" {
  description = "DynamoDB table ARN, or null when disabled."
  value       = local.dynamodb_table_arn
}

output "iam_role_name" {
  description = "IAM role name, or null when disabled."
  value       = one(aws_iam_role.app[*].name)
}

output "iam_role_arn" {
  description = "IAM role ARN, or null when disabled."
  value       = one(aws_iam_role.app[*].arn)
}

output "iam_policy_arn" {
  description = "IAM policy ARN, or null when disabled."
  value       = one(aws_iam_policy.app[*].arn)
}

output "ssm_parameter_names" {
  description = "Map of SSM parameter names (empty map when disabled)."
  value       = { for k, p in aws_ssm_parameter.app : k => p.name }
}

output "cloudwatch_log_group_names" {
  description = "Map of CloudWatch log group names (empty map when disabled)."
  value       = { for k, lg in aws_cloudwatch_log_group.app : k => lg.name }
}

output "security_group_id" {
  description = "Security group ID."
  value       = aws_security_group.app.id
}

output "security_group_name" {
  description = "Security group name."
  value       = aws_security_group.app.name
}

output "security_group_ingress_rule_count" {
  description = "Number of ingress rules rendered (0 when allowed_cidr_blocks is empty)."
  value       = length(local.sg_ingress_rules)
}

output "ec2_instance_id" {
  description = "EC2 test instance ID, or null when disabled."
  value       = one(aws_instance.test[*].id)
}

output "ec2_instance_profile_name" {
  description = "EC2 instance profile name, or null when disabled."
  value       = one(aws_iam_instance_profile.app[*].name)
}

output "enabled_features" {
  description = "Summary of feature flags for this environment."
  value = {
    versioning      = var.enable_versioning
    dynamodb        = var.enable_dynamodb
    iam_role        = var.enable_iam_role
    ssm_parameters  = var.enable_ssm_parameters
    cloudwatch_logs = var.enable_cloudwatch_logs
    lifecycle_rule  = var.enable_lifecycle_rule
    ec2_test        = var.enable_ec2_test_instance
    prevent_destroy = var.prevent_destroy
  }
}
