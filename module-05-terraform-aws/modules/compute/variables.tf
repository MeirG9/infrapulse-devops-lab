variable "project_name" {
  description = "Project identifier used for resource naming and tagging."
  type        = string
  default     = "infrapulse"

  validation {
    condition     = length(trimspace(var.project_name)) > 0
    error_message = "project_name must be a non-empty string."
  }
}

variable "environment" {
  description = "Deployment environment name (e.g., dev, staging, prod)."
  type        = string

  validation {
    condition     = length(trimspace(var.environment)) > 0
    error_message = "environment must be a non-empty string."
  }
}

variable "vpc_id" {
  description = "ID of the VPC where compute and load balancer resources are deployed."
  type        = string

  validation {
    condition     = startswith(var.vpc_id, "vpc-")
    error_message = "vpc_id must be a valid AWS VPC ID starting with 'vpc-'."
  }
}

variable "public_subnet_ids" {
  description = "List of public subnet IDs across at least two AZs for the Application Load Balancer."
  type        = list(string)

  validation {
    condition     = length(var.public_subnet_ids) >= 2
    error_message = "public_subnet_ids must contain at least two subnets for ALB high availability."
  }
}

variable "private_subnet_id" {
  description = "Private subnet ID where the EC2 application instance is launched."
  type        = string

  validation {
    condition     = startswith(var.private_subnet_id, "subnet-")
    error_message = "private_subnet_id must be a valid AWS Subnet ID starting with 'subnet-'."
  }
}

variable "instance_type" {
  description = "EC2 instance type for the application server."
  type        = string
  default     = "t3.micro"
}

variable "app_port" {
  description = "TCP port on which the application listens on the EC2 instance."
  type        = number
  default     = 18080

  validation {
    condition     = var.app_port >= 1 && var.app_port <= 65535
    error_message = "app_port must be a valid TCP port between 1 and 65535."
  }
}

variable "allowed_ingress_cidrs" {
  description = "List of IPv4 CIDR blocks allowed to reach the ALB over HTTP (e.g., ['203.0.113.10/32'])."
  type        = list(string)

  validation {
    condition     = length(var.allowed_ingress_cidrs) > 0 && alltrue([for cidr in var.allowed_ingress_cidrs : can(cidrhost(cidr, 0))])
    error_message = "allowed_ingress_cidrs must contain at least one valid IPv4 CIDR block."
  }
}

variable "ssm_bucket_arn" {
  description = "ARN of the S3 bucket used by Ansible over SSM for file transfer."
  type        = string

  validation {
    condition     = startswith(var.ssm_bucket_arn, "arn:aws:s3:::")
    error_message = "ssm_bucket_arn must be a valid S3 bucket ARN starting with 'arn:aws:s3:::'."
  }
}

variable "ec2_permissions_boundary_arn" {
  description = "ARN of the IAM permissions boundary attached to the EC2 IAM role."
  type        = string

  validation {
    condition     = can(regex("^arn:aws:iam::[0-9]{12}:policy/.+$", var.ec2_permissions_boundary_arn))
    error_message = "ec2_permissions_boundary_arn must be a valid IAM policy ARN."
  }
}
