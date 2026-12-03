# terraform test: runs with a mock AWS provider, so no credentials or cloud calls.
mock_provider "aws" {}

variables {
  environment   = "test"
  owner         = "platform-team"
  cost_center   = "CC-TEST"
  vpc_id        = "vpc-123"
  subnet_id     = "subnet-123"
  admin_cidrs   = ["10.0.0.0/8"]
  golden_ami_id = "ami-123"
  vm_count      = 2
}

run "creates_requested_vm_count" {
  command = plan
  assert {
    condition     = length(aws_instance.vm) == 2
    error_message = "Expected 2 VMs"
  }
}

run "imdsv2_enforced" {
  command = plan
  assert {
    condition     = alltrue([for i in aws_instance.vm : i.metadata_options[0].http_tokens == "required"])
    error_message = "All instances must require IMDSv2"
  }
}

run "bucket_is_private" {
  command = plan
  assert {
    condition     = aws_s3_bucket_public_access_block.artifacts.block_public_acls && aws_s3_bucket_public_access_block.artifacts.restrict_public_buckets
    error_message = "Artifacts bucket must block public access"
  }
}

run "ssh_not_open_to_internet" {
  command = plan
  assert {
    condition     = !contains(flatten([for r in aws_security_group.vm.ingress : r.cidr_blocks]), "0.0.0.0/0")
    error_message = "SSH must not be open to 0.0.0.0/0"
  }
}
