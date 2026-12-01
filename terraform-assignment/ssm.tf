###############################################################################
# ssm.tf
# One Standard-tier String parameter per entry in var.ssm_parameters.
# for_each is used (not count) so each parameter is keyed by name; adding or
# removing one entry never forces re-creation of the others.
###############################################################################

resource "aws_ssm_parameter" "app" {
  for_each = var.enable_ssm_parameters ? var.ssm_parameters : {}

  name        = "${local.ssm_path_prefix}/${each.key}"
  description = "${each.key} for ${local.name_prefix}"
  type        = "String"
  tier        = "Standard"
  value       = each.value

  tags = {
    Name = "${local.ssm_path_prefix}/${each.key}"
  }
}
