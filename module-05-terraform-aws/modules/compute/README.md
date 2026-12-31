# Compute Module (`modules/compute`)

Provisions a hardened, zero-SSH compute stack on AWS consisting of a private Ubuntu 24.04 LTS EC2 instance managed via AWS Systems Manager (SSM) and fronted by a public Application Load Balancer (ALB).

## Architecture & Security Highlights

- **Zero Port 22:** No SSH key pairs or inbound port 22 rules. Access and Ansible provisioning run over AWS SSM using `AmazonSSMManagedInstanceCore` and a scoped S3 bucket policy, capped by an IAM Permissions Boundary.
- **Security Group chaining:** Standalone `aws_vpc_security_group_*_rule` resources restrict ALB egress and EC2 ingress strictly to `var.app_port` between the two security groups.
- **Hardened compute:** Private subnet placement (`associate_public_ip_address = false`), enforced IMDSv2 (`http_tokens = "required"`, `http_put_response_hop_limit = 1`), and an encrypted `gp3` root EBS volume.
- **AMI drift protection:** Dynamically resolves the latest Canonical Ubuntu 24.04 LTS (`noble`) AMI while ignoring future AMI updates in `lifecycle` to avoid unintended instance replacement.
- **ALB hardening:** Drops invalid HTTP header fields (`drop_invalid_header_fields = true`) and restricts HTTP ingress strictly to `var.allowed_ingress_cidrs`.

## Usage

```hcl
module "compute" {
  source = "./modules/compute"

  project_name                 = "infrapulse"
  environment                  = "dev"
  vpc_id                       = module.network.vpc_id
  public_subnet_ids            = module.network.public_subnet_ids
  private_subnet_id            = module.network.private_subnet_ids[0]
  instance_type                = "t3.micro"
  app_port                     = 18080
  allowed_ingress_cidrs        = ["203.0.113.10/32"]
  ssm_bucket_arn               = "arn:aws:s3:::infrapulse-ssm-transfer-bucket"
  ec2_permissions_boundary_arn = "arn:aws:iam::123456789012:policy/infrapulse-ec2-permissions-boundary"
}
```

## Requirements

| Name | Version |
|------|---------|
| terraform | >= 1.11.0 |
| aws | ~> 6.0 |

## Providers

| Name | Version |
|------|---------|
| aws | ~> 6.0 |

## Inputs

| Name | Description | Type | Default | Required |
|------|-------------|------|---------|:--------:|
| `project_name` | Project identifier used for resource naming and tagging. | `string` | `"infrapulse"` | no |
| `environment` | Deployment environment name (e.g., `dev`, `staging`, `prod`). | `string` | n/a | yes |
| `vpc_id` | ID of the VPC where compute and load balancer resources are deployed. | `string` | n/a | yes |
| `public_subnet_ids` | List of public subnet IDs across at least two AZs for the ALB. | `list(string)` | n/a | yes |
| `private_subnet_id` | Private subnet ID where the EC2 application instance is launched. | `string` | n/a | yes |
| `instance_type` | EC2 instance type for the application server. | `string` | `"t3.micro"` | no |
| `app_port` | TCP port on which the application listens on the EC2 instance. | `number` | `18080` | no |
| `allowed_ingress_cidrs` | List of IPv4 CIDR blocks allowed to reach the ALB over HTTP. | `list(string)` | n/a | yes |
| `ssm_bucket_arn` | ARN of the S3 bucket used by Ansible over SSM for file transfer. | `string` | n/a | yes |
| `ec2_permissions_boundary_arn` | ARN of the IAM permissions boundary attached to the EC2 IAM role. | `string` | n/a | yes |

## Outputs

| Name | Description |
|------|-------------|
| `alb_dns_name` | Public DNS name of the Application Load Balancer. |
| `instance_id` | ID of the private EC2 application instance (used for SSM sessions and Ansible). |
| `instance_private_ip` | Private IPv4 address of the EC2 application instance. |
| `ec2_security_group_id` | ID of the security group attached to the EC2 instance. |
