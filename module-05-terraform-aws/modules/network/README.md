# Network Module

Provisions a VPC with public and private subnets across availability zones, an Internet Gateway, route tables, explicit route resources, and an optional NAT Gateway.

## Inputs

| Name | Description | Type | Default | Required |
| --- | --- | --- | --- | --- |
| `project_name` | Prefix used for naming and tagging resources. | `string` | `"infrapulse"` | no |
| `environment` | Target deployment environment (e.g., dev, staging, prod). | `string` | n/a | yes |
| `vpc_cidr` | IPv4 CIDR block for the VPC. | `string` | `"10.50.0.0/16"` | no |
| `availability_zones` | Availability zones used for subnet placement. | `list(string)` | `["us-east-1a", "us-east-1b"]` | no |
| `public_subnet_cidrs` | IPv4 CIDR blocks for public subnets, aligned with `availability_zones`. | `list(string)` | `["10.50.1.0/24", "10.50.2.0/24"]` | no |
| `private_subnet_cidrs` | IPv4 CIDR blocks for private subnets, aligned with `availability_zones`. | `list(string)` | `["10.50.11.0/24", "10.50.12.0/24"]` | no |
| `enable_nat_gateway` | Provision NAT gateways for outbound traffic from private subnets. | `bool` | `true` | no |

## Outputs

| Name | Description |
| --- | --- |
| `vpc_id` | ID of the created VPC. |
| `public_subnet_ids` | IDs of the created public subnets. |
| `private_subnet_ids` | IDs of the created private subnets. |