# INFRASTRUCTURE LANE example: AWS-native resources + external VM infrastructure.
locals {
  name = "platform-${var.environment}"
}

# ---------- AWS-native resource: artifacts / logs bucket ----------
resource "aws_s3_bucket" "artifacts" {
  bucket = "${local.name}-artifacts"
}

resource "aws_s3_bucket_public_access_block" "artifacts" {
  bucket                  = aws_s3_bucket.artifacts.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_versioning" "artifacts" {
  bucket = aws_s3_bucket.artifacts.id
  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_bucket_server_side_encryption_configuration" "artifacts" {
  bucket = aws_s3_bucket.artifacts.id
  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "aws:kms"
    }
  }
}

# ---------- External VM infrastructure (configured afterwards by AAP) ----------
resource "aws_security_group" "vm" {
  name        = "${local.name}-vm"
  description = "External VMs - SSH from corporate/AAP only"
  vpc_id      = var.vpc_id

  ingress {
    description = "SSH from AAP / corporate"
    from_port   = 22
    to_port     = 22
    protocol    = "tcp"
    cidr_blocks = var.admin_cidrs
  }

  egress {
    description = "All outbound"
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }
}

resource "aws_instance" "vm" {
  count                  = var.vm_count
  ami                    = var.golden_ami_id
  instance_type          = var.instance_type
  subnet_id              = var.subnet_id
  vpc_security_group_ids = [aws_security_group.vm.id]

  metadata_options {
    http_tokens   = "required" # IMDSv2 (enforced by policy/terraform.rego)
    http_endpoint = "enabled"
  }

  root_block_device {
    encrypted   = true
    volume_size = 40
  }

  tags = {
    Name     = "${local.name}-vm-${count.index + 1}"
    AapGroup = "linux_external"
  }
}
