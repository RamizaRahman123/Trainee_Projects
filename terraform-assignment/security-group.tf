###############################################################################
# security-group.tf
# Security group only (free). Ingress rules are generated with a dynamic block
# from var.ingress_rules, and only when var.allowed_cidr_blocks is non-empty
# (local.sg_ingress_rules). Prod passes an empty list, so it gets no ingress.
###############################################################################

resource "aws_security_group" "app" {
  name        = local.names.app_sg
  description = "App security group for ${local.name_prefix}"
  vpc_id      = local.vpc_id

  dynamic "ingress" {
    for_each = local.sg_ingress_rules

    content {
      description = ingress.value.description
      from_port   = ingress.value.from_port
      to_port     = ingress.value.to_port
      protocol    = ingress.value.protocol
      cidr_blocks = var.allowed_cidr_blocks
    }
  }

  egress {
    description = "Outbound traffic"
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = var.egress_cidr_blocks
  }

  tags = {
    Name = local.names.app_sg
  }

  lifecycle {
    create_before_destroy = true
  }
}
