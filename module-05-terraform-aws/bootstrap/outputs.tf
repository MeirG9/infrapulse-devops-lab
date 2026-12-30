output "state_bucket_name" {
  description = "Name of the S3 bucket storing Terraform remote state."
  value       = aws_s3_bucket.tfstate.bucket
}

output "ssm_bucket_name" {
  description = "Name of the S3 bucket used for Ansible SSM transfers."
  value       = aws_s3_bucket.ssm_transfer.bucket
}

output "ssm_bucket_arn" {
  description = "ARN of the S3 bucket used for Ansible SSM transfers."
  value       = aws_s3_bucket.ssm_transfer.arn
}

output "terraform_execution_role_arn" {
  description = "ARN of the IAM role assumed by Terraform during execution."
  value       = aws_iam_role.terraform_execution.arn
}

output "ec2_permissions_boundary_arn" {
  description = "ARN of the IAM permissions boundary required on Terraform-created EC2 roles."
  value       = aws_iam_policy.ec2_permissions_boundary.arn
}
