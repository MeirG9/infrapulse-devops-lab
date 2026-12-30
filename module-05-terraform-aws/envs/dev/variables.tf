variable "aws_region" {
  description = "AWS region for deploying the dev environment."
  type        = string
  default     = "us-east-1"
}

variable "aws_account_id" {
  description = "Allowed 12-digit AWS account ID (guardrail against wrong-account applies)."
  type        = string

  validation {
    condition     = can(regex("^[0-9]{12}$", var.aws_account_id))
    error_message = "aws_account_id must be a valid 12-digit AWS account ID."
  }
}

variable "terraform_execution_role_arn" {
  description = "IAM Role ARN assumed by Terraform to provision environment resources."
  type        = string

  validation {
    condition     = can(regex("^arn:aws:iam::[0-9]{12}:role/.+$", var.terraform_execution_role_arn))
    error_message = "terraform_execution_role_arn must be a valid IAM Role ARN."
  }
}

variable "project_name" {
  description = "Project identifier used for naming and tagging."
  type        = string
  default     = "infrapulse"
}

variable "environment" {
  description = "Target deployment environment name."
  type        = string
  default     = "dev"
}

variable "ssm_bucket_arn" {
  description = "ARN of the bootstrap S3 bucket used for Ansible over SSM file transfers."
  type        = string

  validation {
    condition     = startswith(var.ssm_bucket_arn, "arn:aws:s3:::")
    error_message = "ssm_bucket_arn must be a valid S3 bucket ARN starting with 'arn:aws:s3:::'."
  }
}

variable "ec2_permissions_boundary_arn" {
  description = "ARN of the bootstrap IAM permissions boundary attached to the EC2 role."
  type        = string

  validation {
    condition     = can(regex("^arn:aws:iam::[0-9]{12}:policy/.+$", var.ec2_permissions_boundary_arn))
    error_message = "ec2_permissions_boundary_arn must be a valid IAM policy ARN."
  }
}

variable "allowed_ingress_cidrs" {
  description = "List of IPv4 CIDRs permitted to access the ALB on HTTP (e.g., your /32 public IP)."
  type        = list(string)

  validation {
    condition     = length(var.allowed_ingress_cidrs) > 0 && alltrue([for cidr in var.allowed_ingress_cidrs : can(cidrhost(cidr, 0))])
    error_message = "allowed_ingress_cidrs must contain at least one valid IPv4 CIDR block."
  }
}

variable "enable_nat_gateway" {
  description = "Enable NAT Gateway in the network module for private subnet outbound access."
  type        = bool
  default     = true
}