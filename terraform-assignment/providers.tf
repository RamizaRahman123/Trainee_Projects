###############################################################################
# providers.tf
# Single AWS provider. Region comes from the selected tfvars file.
# default_tags pushes local.common_tags onto every taggable resource, so no
# resource has to repeat the tag map.
###############################################################################

provider "aws" {
  region = var.aws_region

  default_tags {
    tags = local.common_tags
  }
}
