variable "region" {
  type        = string
  description = "AWS region"
  default     = "us-east-1"
}

variable "environment" {
  type        = string
  description = "dev | prod"
}

variable "owner" {
  type        = string
  description = "Owning team (required tag)"
}

variable "cost_center" {
  type        = string
  description = "Cost center (required tag)"
}

variable "vpc_id" {
  type        = string
  description = "Existing VPC for external VMs"
}

variable "subnet_id" {
  type        = string
  description = "Private subnet for external VMs"
}

variable "admin_cidrs" {
  type        = list(string)
  description = "Corporate / AAP execution node CIDRs allowed to reach the VMs (SSH/WinRM)"
}

variable "golden_ami_id" {
  type        = string
  description = "Golden RHEL AMI produced by the VM image lane (or your AMI pipeline)"
}

variable "vm_count" {
  type        = number
  description = "Number of external Linux VMs"
  default     = 1
}

variable "instance_type" {
  type        = string
  description = "EC2 instance type"
  default     = "t3.medium"
}
