provider "aws" {
  region = var.region

  default_tags {
    tags = {
      Owner      = var.owner
      CostCenter = var.cost_center
      ManagedBy  = "terraform"
      Repo       = "platform-infra"
      Env        = var.environment
    }
  }
}
