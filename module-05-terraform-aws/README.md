# Module 05: Terraform IaC on AWS (Zero-SSH Architecture)

Provisions a Multi-AZ VPC and ALB with a single private EC2 instance and single NAT Gateway (intentionally sized for dev cost control) using modular Terraform: separate `bootstrap/` and `envs/dev/` root modules, reusable provider-free child modules, S3 native state locking (`use_lockfile = true`), a bounded Terraform execution IAM role, and a zero-SSH private EC2 design.

## Structure
```text
module-05-terraform-aws/
├── bootstrap/                  # One-time baseline: S3 state bucket, SSM bucket, EC2 permissions boundary, execution role
├── modules/
│   ├── network/                # Multi-AZ VPC, public/private subnets, IGW, NAT Gateway, route tables
│   └── compute/                # Private EC2 (Ubuntu 24.04, IMDSv2, bounded SSM role), SG chaining, public ALB
└── envs/
    └── dev/                    # Live environment wiring modules + remote S3 backend
```

## Security & Design Highlights
- **No static AWS access keys:** Uses short-lived `aws login` / SSO sessions and assumes `infrapulse-terraform-execution-role` guarded by `allowed_account_ids`.
- **Region-scoped, IAM-bounded Terraform execution role:**
  - EC2 and ALB actions are restricted to the target region via `aws:RequestedRegion`.
  - Role creation and management are narrowed to `arn:aws:iam::<account>:role/infrapulse-*-ec2-*` (never matching `infrapulse-terraform-execution-role`).
  - `iam:CreateRole` requires attaching `infrapulse-ec2-permissions-boundary`, capping any created EC2 role strictly to SSM core actions and the dedicated SSM transfer bucket.
  - `iam:AttachRolePolicy` / `iam:DetachRolePolicy` are restricted via `iam:PolicyARN` strictly to `AmazonSSMManagedInstanceCore`.
  - Explicit `Deny` statements block modifying the execution role, its policy, or removing permissions boundaries from EC2 workload roles.
- **Native S3 state locking:** Uses `use_lockfile = true` with versioning, AES256 encryption, public access blocks, a TLS-only bucket policy, and `s3:DeleteObject` restricted to `*.tflock` lock files.
- **Zero-SSH compute:** EC2 sits in a private subnet with no public IP and no port `22`. Access runs over AWS Systems Manager, IMDSv2 is enforced (`hop_limit = 1`), and only the ALB Security Group can reach EC2 on port `18080`.

## IAM Escalation Prevention & Tradeoffs
- **Two escalation paths closed:** An initial `role/infrapulse-*` wildcard accidentally matched `infrapulse-terraform-execution-role` itself, allowing self-escalation via `iam:PutRolePolicy` / `AttachRolePolicy`. Even after narrowing the prefix to `infrapulse-*-ec2-*` and adding an explicit self-`Deny`, unrestricted `iam:CreateRole` + `PutRolePolicy` + `iam:PassRole` + `ec2:RunInstances` would still allow launching an EC2 instance with an admin inline policy.
- **How it is bounded (AWS delegated IAM pattern):** `iam:CreateRole` is permitted only when `infrapulse-ec2-permissions-boundary` is attached, `iam:AttachRolePolicy` is locked via `iam:PolicyARN` to `AmazonSSMManagedInstanceCore`, and explicit `Deny` statements block modifying the execution role, its policy, or removing the boundary from EC2 roles. Effective EC2 permissions are capped at the intersection with the boundary (the 25 `AmazonSSMManagedInstanceCore` actions + the single SSM transfer S3 bucket).
- **Intentional tradeoffs:**
  - `ec2:*` and `elasticloadbalancing:*` remain broad within `var.aws_region` (a cost/blast-radius tradeoff acceptable for a short-lived dev lab; production environments pair this with AWS Organizations SCPs or split network/compute roles).
  - Adding a new legitimate AWS permission to EC2 requires a two-step update (admin updates the boundary in `bootstrap/`, then `envs/dev/` updates the role) — intentional separation of duties at the cost of extra maintenance friction.
  - Because AWS permissions boundaries cannot reference a managed policy directly, the 25 `AmazonSSMManagedInstanceCore` actions are listed explicitly in `bootstrap/main.tf` and must be kept in sync if AWS adds new required actions.

## How to Run

### 1. Bootstrap (run once per AWS account)
```bash
cd bootstrap
cp terraform.tfvars.example terraform.tfvars   # Fill in your account ID, principal ARN, and unique bucket names
terraform init
terraform fmt -recursive -check && terraform validate
terraform plan && terraform apply
```

### 2. Deploy `envs/dev`
```bash
cd ../envs/dev
cp backend.hcl.example backend.hcl             # Set your bootstrap state bucket name
cp terraform.tfvars.example terraform.tfvars   # Set role ARN, permissions boundary ARN, SSM bucket ARN, and your public IP (/32)

terraform init -backend-config=backend.hcl
terraform validate
terraform plan && terraform apply
```

Verify the private EC2 registered in SSM (no SSH needed):
```bash
aws ssm describe-instance-information --profile <your-profile> \
  --filters "Key=InstanceIds,Values=<INSTANCE_ID>" \
  --query "InstanceInformationList[*].[InstanceId,PingStatus,PlatformName,IPAddress]" \
  --output table
```

### 3. Tear Down (avoid ongoing NAT Gateway / ALB charges)
```bash
terraform destroy
```

## Fault Scenarios Tested
- **Blocked egress on private EC2:** Removed the EC2 outbound Security Group rule, ran `curl` on the private instance via `aws ssm send-command` and saw `exit 28` (connection timed out), restored the rule via Terraform, and confirmed `HTTP/2 200` in `54ms`.
- **Managed drift vs. shadow resource:** Tested adding an unmanaged manual Security Group rule (outside Terraform state) versus deleting a managed ingress rule (detected on `terraform plan` and reconciled with `terraform apply`).
