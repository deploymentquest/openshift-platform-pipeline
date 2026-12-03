output "artifacts_bucket" {
  description = "Artifacts bucket name"
  value       = aws_s3_bucket.artifacts.bucket
}

output "aap_hosts" {
  description = "Private IPs handed to AAP as the job limit (VM provisioned -> AAP configuration)"
  value       = aws_instance.vm[*].private_ip
}
