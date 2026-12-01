# ---------------------------------------------------------------------------
# dev.tfvars - lightweight, the ONLY environment that is applied
# ---------------------------------------------------------------------------
environment = "dev"
company     = "bjit"
project     = "tfassign"
owner_name  = "ramiza"
owner_id    = "30254"
aws_region  = "us-east-1"

enable_versioning        = false
enable_dynamodb          = true
enable_iam_role          = true
enable_ssm_parameters    = true
enable_cloudwatch_logs   = true
enable_lifecycle_rule    = true
enable_ec2_test_instance = false
prevent_destroy          = false

lifecycle_expiration_days          = 7
noncurrent_version_expiration_days = 7

dynamodb_hash_key = "id"

ssm_parameters = {
  app_name     = "terraform-training"
  log_level    = "INFO"
  feature_flag = "true"
}

log_groups = {
  app    = 7
  worker = 7
}

vpc_id              = null
allowed_cidr_blocks = ["10.0.0.0/16"]
egress_cidr_blocks  = ["0.0.0.0/0"]

ingress_rules = {
  https = {
    from_port   = 443
    to_port     = 443
    protocol    = "tcp"
    description = "HTTPS from internal network"
  }
}

iam_trusted_services = ["ec2.amazonaws.com"]

ec2_instance_type     = "t3.micro"
ec2_ami_ssm_parameter = "/aws/service/ami-amazon-linux-latest/al2023-ami-kernel-default-x86_64"
ec2_root_volume_size  = 8

tags = {
  Owner      = "Ramiza"
  CostCenter = "training"
  ManagedBy  = "terraform"
}
