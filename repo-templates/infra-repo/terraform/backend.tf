# Partial backend config. Per-environment values live in envs/<env>.backend.hcl
# (terraform init -backend-config=envs/dev.backend.hcl). Native S3 locking needs Terraform 1.10+.
terraform {
  backend "s3" {}
}
