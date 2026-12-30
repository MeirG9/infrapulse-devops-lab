variable "aws_region" {
  type        = string
  default     = "us-east-1"
  description = "AWS region where bootstrap resources are provisioned."
}

variable "aws_account_id" {
  type        = string
  description = "12-digit AWS account ID targeted by bootstrap."

  validation {
    condition     = can(regex("^[0-9]{12}$", var.aws_account_id))
    error_message = "aws_account_id must be a 12-digit AWS account ID."
  }
}

variable "project_name" {
  type        = string
  default     = "infrapulse"
  description = "Project prefix used for naming and tagging bootstrap resources."
}

variable "admin_principal_arn" {
  type        = string
  description = "IAM principal ARN allowed to assume the Terraform execution role."
}

variable "state_bucket_name" {
  type        = string
  description = "Name of the S3 bucket used to store Terraform remote state."
}

variable "ssm_bucket_name" {
  type        = string
  description = "Name of the S3 bucket used for SSM artifacts or backups."
}