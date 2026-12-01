###############################################################################
# variables.tf
# Every input the project needs. Environment-specific values live ONLY in
# envs/<env>.tfvars. Validations enforce environment, naming, cost-related
# flags and lifecycle values. Cross-variable validations need Terraform >= 1.9.
###############################################################################

#------------------------------------------------------------------------------
# Identity and naming
#------------------------------------------------------------------------------

variable "environment" {
  description = "Deployment environment: dev, staging or prod."
  type        = string

  validation {
    condition     = contains(["dev", "staging", "prod"], var.environment)
    error_message = "Environment must be one of: dev, staging, prod."
  }
}

variable "company" {
  description = "Company short name used as the first part of every resource name."
  type        = string

  validation {
    condition     = can(regex("^[a-z0-9]{2,10}$", var.company))
    error_message = "Company must be 2-10 characters, lowercase letters and numbers only."
  }
}

variable "project" {
  description = "Project short name used in every resource name."
  type        = string

  validation {
    condition     = can(regex("^[a-z0-9-]+$", var.project))
    error_message = "Project must be lowercase and may contain numbers and hyphens only."
  }

  validation {
    condition     = length(var.project) >= 2 && length(var.project) <= 12
    error_message = "Project must be between 2 and 12 characters so names stay under AWS length limits."
  }
}

variable "owner_name" {
  description = "Owner/student name used in every resource name."
  type        = string

  validation {
    condition     = can(regex("^[a-z]{2,15}$", var.owner_name))
    error_message = "owner_name must be 2-15 lowercase letters (no spaces, digits or symbols)."
  }
}

variable "owner_id" {
  description = "Owner/student ID used in every resource name."
  type        = string

  validation {
    condition     = can(regex("^[0-9]{1,10}$", var.owner_id))
    error_message = "owner_id must contain digits only (1-10 digits)."
  }
}

variable "aws_region" {
  description = "AWS region. Must exist in local.region_short."
  type        = string

  validation {
    condition     = contains(["us-east-1", "us-east-2", "us-west-2"], var.aws_region)
    error_message = "aws_region must be one of: us-east-1, us-east-2, us-west-2."
  }
}

variable "tags" {
  description = "Base tags applied to every resource. Prod requires stricter tags."
  type        = map(string)

  validation {
    condition = alltrue([
      for k in ["Owner", "CostCenter", "ManagedBy"] : trimspace(lookup(var.tags, k, "")) != ""
    ])
    error_message = "tags must contain non-empty Owner, CostCenter and ManagedBy keys."
  }

  validation {
    condition     = lookup(var.tags, "ManagedBy", "") == "terraform"
    error_message = "tags.ManagedBy must be exactly \"terraform\"."
  }

  validation {
    condition = var.environment != "prod" || alltrue([
      for k in ["Environment", "DataClass"] : trimspace(lookup(var.tags, k, "")) != ""
    ])
    error_message = "Prod requires stricter tags: Environment and DataClass must also be set."
  }

  validation {
    condition     = lookup(var.tags, "Environment", var.environment) == var.environment
    error_message = "If tags.Environment is set it must match var.environment."
  }
}

#------------------------------------------------------------------------------
# Feature flags (cost-related)
#------------------------------------------------------------------------------

variable "enable_versioning" {
  description = "Enable S3 bucket versioning."
  type        = bool

  validation {
    condition     = var.environment == "dev" || var.enable_versioning
    error_message = "S3 versioning must be enabled in staging and prod."
  }

  validation {
    condition     = var.environment != "dev" || !var.enable_versioning
    error_message = "S3 versioning must be disabled in dev to keep storage cost minimal."
  }
}

variable "enable_dynamodb" {
  description = "Create the DynamoDB config table (PAY_PER_REQUEST)."
  type        = bool

  validation {
    condition     = var.environment != "prod" || var.enable_dynamodb
    error_message = "All core resources must be enabled in prod: enable_dynamodb must be true."
  }
}

variable "enable_iam_role" {
  description = "Create the least-privilege IAM role and policy."
  type        = bool

  validation {
    condition     = var.environment != "prod" || var.enable_iam_role
    error_message = "All core resources must be enabled in prod: enable_iam_role must be true."
  }
}

variable "enable_ssm_parameters" {
  description = "Create SSM String parameters from var.ssm_parameters."
  type        = bool

  validation {
    condition     = var.environment != "prod" || var.enable_ssm_parameters
    error_message = "All core resources must be enabled in prod: enable_ssm_parameters must be true."
  }
}

variable "enable_cloudwatch_logs" {
  description = "Create CloudWatch log groups from var.log_groups."
  type        = bool

  validation {
    condition     = var.environment != "prod" || var.enable_cloudwatch_logs
    error_message = "All core resources must be enabled in prod: enable_cloudwatch_logs must be true."
  }
}

variable "enable_lifecycle_rule" {
  description = "Create the S3 lifecycle configuration."
  type        = bool

  validation {
    condition     = var.environment != "prod" || var.enable_lifecycle_rule
    error_message = "All core resources must be enabled in prod: enable_lifecycle_rule must be true."
  }
}

variable "enable_ec2_test_instance" {
  description = "Create the optional free-tier EC2 test instance. Disabled by default."
  type        = bool
  default     = false

  validation {
    condition     = !(var.environment == "prod" && var.enable_ec2_test_instance)
    error_message = "EC2 test instance must never be enabled in prod."
  }

  validation {
    condition     = !(var.environment == "staging" && var.enable_ec2_test_instance)
    error_message = "EC2 test instance is only allowed in dev (staging must keep it disabled)."
  }
}

variable "prevent_destroy" {
  description = "Protect stateful resources (S3 bucket, DynamoDB table) from destroy."
  type        = bool

  validation {
    condition     = var.prevent_destroy == (var.environment == "prod")
    error_message = "prevent_destroy must be true in prod and false in dev/staging."
  }
}

#------------------------------------------------------------------------------
# Lifecycle values
#------------------------------------------------------------------------------

variable "lifecycle_expiration_days" {
  description = "Days after which current S3 objects expire."
  type        = number

  validation {
    condition = (
      var.lifecycle_expiration_days >= 1 &&
      var.lifecycle_expiration_days <= 3650 &&
      floor(var.lifecycle_expiration_days) == var.lifecycle_expiration_days
    )
    error_message = "lifecycle_expiration_days must be a whole number between 1 and 3650."
  }

  validation {
    condition     = var.environment != "dev" || var.lifecycle_expiration_days <= 30
    error_message = "Dev lifecycle_expiration_days must be 30 or less to control storage cost."
  }

  validation {
    condition     = var.environment != "prod" || var.lifecycle_expiration_days >= 90
    error_message = "Prod lifecycle_expiration_days must be at least 90 days."
  }
}

variable "noncurrent_version_expiration_days" {
  description = "Days after which non-current object versions expire (only used when versioning is enabled)."
  type        = number

  validation {
    condition = (
      var.noncurrent_version_expiration_days >= 1 &&
      var.noncurrent_version_expiration_days <= 3650 &&
      floor(var.noncurrent_version_expiration_days) == var.noncurrent_version_expiration_days
    )
    error_message = "noncurrent_version_expiration_days must be a whole number between 1 and 3650."
  }
}

#------------------------------------------------------------------------------
# Resource content
#------------------------------------------------------------------------------

variable "dynamodb_hash_key" {
  description = "Partition (hash) key attribute name for the DynamoDB table."
  type        = string

  validation {
    condition     = can(regex("^[A-Za-z0-9_.-]{1,255}$", var.dynamodb_hash_key))
    error_message = "dynamodb_hash_key may contain letters, numbers, underscore, dot and hyphen only."
  }
}

variable "ssm_parameters" {
  description = "Map of SSM String parameters to create (key = parameter leaf name)."
  type        = map(string)

  validation {
    condition     = length(var.ssm_parameters) <= 10
    error_message = "A maximum of 10 SSM parameters is allowed."
  }

  validation {
    condition = alltrue([
      for k, v in var.ssm_parameters : can(regex("^[a-z0-9_]+$", k)) && length(v) > 0 && length(v) <= 4096
    ])
    error_message = "SSM keys must be lowercase/numbers/underscore; values must be 1-4096 characters (Standard tier)."
  }
}

variable "log_groups" {
  description = "Map of CloudWatch log groups: key = log group short name, value = retention in days."
  type        = map(number)

  validation {
    condition = alltrue([
      for k, v in var.log_groups : contains(
        [1, 3, 5, 7, 14, 30, 60, 90, 120, 150, 180, 365, 400, 545, 731, 1096, 1827, 2192, 2557, 2922, 3288, 3653],
        v
      )
    ])
    error_message = "Each log group retention must be a value CloudWatch supports (1, 3, 5, 7, 14, 30, 60, 90, ...)."
  }

  validation {
    condition     = var.environment == "prod" || alltrue([for v in values(var.log_groups) : v <= 30])
    error_message = "Non-prod log retention must be 30 days or less (short retention for cost control)."
  }

  validation {
    condition     = alltrue([for k in keys(var.log_groups) : can(regex("^[a-z0-9-]+$", k))])
    error_message = "Log group keys must be lowercase letters, numbers and hyphens only."
  }
}

#------------------------------------------------------------------------------
# Networking
#------------------------------------------------------------------------------

variable "vpc_id" {
  description = "VPC for the security group. null = use the account's default VPC."
  type        = string
  nullable    = true

  validation {
    condition     = var.vpc_id == null || can(regex("^vpc-[0-9a-f]+$", var.vpc_id))
    error_message = "vpc_id must be null or a valid VPC ID (vpc-xxxxxxxx)."
  }
}

variable "allowed_cidr_blocks" {
  description = "CIDR blocks allowed by the security group ingress rules. Empty list = no ingress."
  type        = list(string)

  validation {
    condition     = alltrue([for c in var.allowed_cidr_blocks : can(cidrnetmask(c))])
    error_message = "Every allowed_cidr_blocks entry must be a valid IPv4 CIDR."
  }

  validation {
    condition     = !contains(var.allowed_cidr_blocks, "0.0.0.0/0")
    error_message = "0.0.0.0/0 is not allowed in allowed_cidr_blocks."
  }
}

variable "ingress_rules" {
  description = "Ingress rules applied to allowed_cidr_blocks."
  type = map(object({
    from_port   = number
    to_port     = number
    protocol    = string
    description = string
  }))

  validation {
    condition = alltrue([
      for k, r in var.ingress_rules :
      r.from_port >= 0 && r.to_port <= 65535 && r.from_port <= r.to_port && contains(["tcp", "udp"], r.protocol)
    ])
    error_message = "Ingress rules need valid ports (0-65535, from <= to) and protocol tcp or udp."
  }
}

variable "egress_cidr_blocks" {
  description = "CIDR blocks allowed for outbound traffic from the security group."
  type        = list(string)

  validation {
    condition     = alltrue([for c in var.egress_cidr_blocks : can(cidrnetmask(c))])
    error_message = "Every egress_cidr_blocks entry must be a valid IPv4 CIDR."
  }
}

#------------------------------------------------------------------------------
# IAM
#------------------------------------------------------------------------------

variable "iam_trusted_services" {
  description = "AWS service principals allowed to assume the app role."
  type        = list(string)

  validation {
    condition = length(var.iam_trusted_services) > 0 && alltrue([
      for s in var.iam_trusted_services : can(regex("^[a-z0-9-]+\\.amazonaws\\.com$", s))
    ])
    error_message = "iam_trusted_services must be a non-empty list like [\"ec2.amazonaws.com\"]."
  }
}

#------------------------------------------------------------------------------
# Optional EC2 (free tier only)
#------------------------------------------------------------------------------

variable "ec2_instance_type" {
  description = "Instance type for the optional EC2 test instance (free-tier types only)."
  type        = string

  validation {
    condition     = contains(["t2.micro", "t3.micro"], var.ec2_instance_type)
    error_message = "Only free-tier instance types are allowed: t2.micro or t3.micro."
  }
}

variable "ec2_ami_ssm_parameter" {
  description = "Public AWS SSM parameter that holds the latest AMI ID."
  type        = string

  validation {
    condition     = can(regex("^/aws/service/", var.ec2_ami_ssm_parameter))
    error_message = "ec2_ami_ssm_parameter must be a public AWS parameter starting with /aws/service/."
  }
}

variable "ec2_root_volume_size" {
  description = "Root volume size (GiB) for the optional EC2 instance."
  type        = number

  validation {
    condition     = var.ec2_root_volume_size >= 8 && var.ec2_root_volume_size <= 30
    error_message = "ec2_root_volume_size must be between 8 and 30 GiB (free-tier limit)."
  }
}
