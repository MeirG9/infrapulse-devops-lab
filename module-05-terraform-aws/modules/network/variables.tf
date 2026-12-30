variable "project_name" {
  type        = string
  default     = "infrapulse"
  description = "Prefix used for naming and tagging resources."
}

variable "environment" {
  type        = string
  description = "Target deployment environment (e.g., dev, staging, prod)."
}

variable "vpc_cidr" {
  type        = string
  default     = "10.50.0.0/16"
  description = "IPv4 CIDR block for the VPC."
}

variable "availability_zones" {
  type        = list(string)
  default     = ["us-east-1a", "us-east-1b"]
  description = "Availability zones used for subnet placement."
}

variable "public_subnet_cidrs" {
  type        = list(string)
  default     = ["10.50.1.0/24", "10.50.2.0/24"]
  description = "IPv4 CIDR blocks for public subnets, aligned with availability_zones."
}

variable "private_subnet_cidrs" {
  type        = list(string)
  default     = ["10.50.11.0/24", "10.50.12.0/24"]
  description = "IPv4 CIDR blocks for private subnets, aligned with availability_zones."
}

variable "enable_nat_gateway" {
  type        = bool
  default     = true
  description = "Provision NAT gateways for outbound traffic from private subnets."
}