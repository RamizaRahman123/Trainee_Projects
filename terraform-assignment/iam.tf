###############################################################################
# iam.tf
# Least-privilege demo role:
#   - trust policy built from var.iam_trusted_services (for expression)
#   - permission policy built with a DYNAMIC "statement" block from
#     local.iam_statements, which only includes statements for resources
#     that are actually enabled
#   - optional instance profile, only when the EC2 test instance is enabled
###############################################################################

data "aws_iam_policy_document" "assume_role" {
  count = var.enable_iam_role ? 1 : 0

  statement {
    sid     = "AllowServiceAssumeRole"
    effect  = "Allow"
    actions = ["sts:AssumeRole"]

    principals {
      type        = "Service"
      identifiers = var.iam_trusted_services
    }
  }
}

data "aws_iam_policy_document" "app" {
  count = var.enable_iam_role ? 1 : 0

  dynamic "statement" {
    for_each = local.iam_statements

    content {
      sid       = statement.value.sid
      effect    = "Allow"
      actions   = statement.value.actions
      resources = statement.value.resources
    }
  }
}

resource "aws_iam_role" "app" {
  count = var.enable_iam_role ? 1 : 0

  name               = local.names.app_role
  description        = "Least-privilege demo role for ${local.name_prefix}"
  assume_role_policy = data.aws_iam_policy_document.assume_role[0].json

  tags = {
    Name = local.names.app_role
  }
}

resource "aws_iam_policy" "app" {
  count = var.enable_iam_role ? 1 : 0

  name        = local.names.app_policy
  description = "Least-privilege access to ${local.name_prefix} resources"
  policy      = data.aws_iam_policy_document.app[0].json

  tags = {
    Name = local.names.app_policy
  }
}

resource "aws_iam_role_policy_attachment" "app" {
  count = var.enable_iam_role ? 1 : 0

  role       = aws_iam_role.app[0].name
  policy_arn = aws_iam_policy.app[0].arn
}

resource "aws_iam_instance_profile" "app" {
  count = local.create_ec2_profile ? 1 : 0

  name = local.names.instance_profile
  role = aws_iam_role.app[0].name

  tags = {
    Name = local.names.instance_profile
  }
}
