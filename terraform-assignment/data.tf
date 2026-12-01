###############################################################################
# data.tf
# Read-only lookups. Nothing here creates or costs anything.
###############################################################################

# Account ID, used in outputs and to build the SSM ARN for the IAM policy.
data "aws_caller_identity" "current" {}

# Partition ("aws", "aws-cn", ...) so ARNs are never hard-coded.
data "aws_partition" "current" {}

# Default VPC lookup, only performed when no vpc_id is supplied in tfvars.
data "aws_vpc" "default" {
  count   = var.vpc_id == null ? 1 : 0
  default = true
}

# Latest AMI ID from the public AWS SSM parameter, only looked up when the
# optional EC2 test instance is enabled.
data "aws_ssm_parameter" "ec2_ami" {
  count = var.enable_ec2_test_instance ? 1 : 0
  name  = var.ec2_ami_ssm_parameter
}
