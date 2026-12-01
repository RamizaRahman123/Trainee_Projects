###############################################################################
# cloudwatch.tf
# One log group per entry in var.log_groups (key = short name,
# value = retention days). Short retention keeps storage cost near zero.
###############################################################################

resource "aws_cloudwatch_log_group" "app" {
  for_each = var.enable_cloudwatch_logs ? var.log_groups : {}

  name              = local.log_group_names[each.key]
  retention_in_days = each.value

  tags = {
    Name = local.log_group_names[each.key]
  }
}
