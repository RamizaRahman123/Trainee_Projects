###############################################################################
# ec2-optional.tf
# OPTIONAL free-tier test instance. Disabled by default
# (var.enable_ec2_test_instance = false in every tfvars file).
# Validation in variables.tf makes it impossible to enable in staging or prod.
# Only enable in dev if your account has free-tier approval.
###############################################################################

resource "aws_instance" "test" {
  count = var.enable_ec2_test_instance ? 1 : 0

  ami                    = data.aws_ssm_parameter.ec2_ami[0].insecure_value
  instance_type          = var.ec2_instance_type
  vpc_security_group_ids = [aws_security_group.app.id]
  iam_instance_profile   = one(aws_iam_instance_profile.app[*].name)

  metadata_options {
    http_tokens = "required"
  }

  root_block_device {
    volume_size           = var.ec2_root_volume_size
    volume_type           = "gp3"
    encrypted             = true
    delete_on_termination = true
  }

  tags = {
    Name = local.names.ec2_test
  }
}
