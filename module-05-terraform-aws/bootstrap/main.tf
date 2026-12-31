# -----------------------------------------------------------------------------
# Remote State S3 Bucket
# -----------------------------------------------------------------------------

resource "aws_s3_bucket" "tfstate" {
  bucket = var.state_bucket_name

  # Prevent accidental destruction of the Terraform remote state bucket.
  lifecycle {
    prevent_destroy = true
  }

  tags = {
    Name        = var.state_bucket_name
    Environment = "Dev"
  }
}

resource "aws_s3_bucket_versioning" "tfstate" {
  bucket = aws_s3_bucket.tfstate.id

  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_bucket_server_side_encryption_configuration" "tfstate" {
  bucket = aws_s3_bucket.tfstate.id

  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

resource "aws_s3_bucket_public_access_block" "tfstate" {
  bucket = aws_s3_bucket.tfstate.id

  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

data "aws_iam_policy_document" "tfstate_tls_only" {
  statement {
    sid    = "DenyInsecureTransport"
    effect = "Deny"

    principals {
      type        = "*"
      identifiers = ["*"]
    }

    actions = ["s3:*"]

    resources = [
      aws_s3_bucket.tfstate.arn,
      "${aws_s3_bucket.tfstate.arn}/*",
    ]

    condition {
      test     = "Bool"
      variable = "aws:SecureTransport"
      values   = ["false"]
    }
  }
}

resource "aws_s3_bucket_policy" "tfstate" {
  bucket = aws_s3_bucket.tfstate.id
  policy = data.aws_iam_policy_document.tfstate_tls_only.json
}

# -----------------------------------------------------------------------------
# Ansible SSM Transfer S3 Bucket
# -----------------------------------------------------------------------------

resource "aws_s3_bucket" "ssm_transfer" {
  bucket        = var.ssm_bucket_name
  force_destroy = true

  tags = {
    Name        = var.ssm_bucket_name
    Environment = "Dev"
  }
}

resource "aws_s3_bucket_server_side_encryption_configuration" "ssm_transfer" {
  bucket = aws_s3_bucket.ssm_transfer.id

  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

resource "aws_s3_bucket_public_access_block" "ssm_transfer" {
  bucket = aws_s3_bucket.ssm_transfer.id

  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_lifecycle_configuration" "ssm_transfer" {
  bucket = aws_s3_bucket.ssm_transfer.id

  rule {
    id     = "expire-temporary-artifacts-1d"
    status = "Enabled"

    filter {}

    expiration {
      days = 1
    }
  }
}

# -----------------------------------------------------------------------------
# Permissions Boundary for Terraform-Provisioned EC2 Workload Roles
# -----------------------------------------------------------------------------

data "aws_iam_policy_document" "ec2_permissions_boundary" {
  # Cap EC2 workload roles to SSM agent core actions only.
  statement {
    sid    = "AllowSsmManagedInstanceCore"
    effect = "Allow"

    actions = [
      "ssm:DescribeAssociation",
      "ssm:GetDeployablePatchSnapshotForInstance",
      "ssm:GetDocument",
      "ssm:DescribeDocument",
      "ssm:GetManifest",
      "ssm:GetParameter",
      "ssm:GetParameters",
      "ssm:ListAssociations",
      "ssm:ListInstanceAssociations",
      "ssm:PutInventory",
      "ssm:PutComplianceItems",
      "ssm:PutConfigurePackageResult",
      "ssm:UpdateAssociationStatus",
      "ssm:UpdateInstanceAssociationStatus",
      "ssm:UpdateInstanceInformation",
      "ssmmessages:CreateControlChannel",
      "ssmmessages:CreateDataChannel",
      "ssmmessages:OpenControlChannel",
      "ssmmessages:OpenDataChannel",
      "ec2messages:AcknowledgeMessage",
      "ec2messages:DeleteMessage",
      "ec2messages:FailMessage",
      "ec2messages:GetEndpoint",
      "ec2messages:GetMessages",
      "ec2messages:SendReply",
    ]

    resources = ["*"]
  }

  # Cap S3 access strictly to the dedicated Ansible SSM transfer bucket.
  statement {
    sid       = "AllowSsmTransferBucketList"
    effect    = "Allow"
    actions   = ["s3:ListBucket"]
    resources = [aws_s3_bucket.ssm_transfer.arn]
  }

  statement {
    sid    = "AllowSsmTransferBucketObjects"
    effect = "Allow"

    actions = [
      "s3:GetObject",
      "s3:PutObject",
      "s3:DeleteObject",
    ]

    resources = ["${aws_s3_bucket.ssm_transfer.arn}/*"]
  }
}

resource "aws_iam_policy" "ec2_permissions_boundary" {
  name        = "${var.project_name}-ec2-permissions-boundary"
  description = "Upper-bound permissions boundary for EC2 IAM roles created by Terraform."
  policy      = data.aws_iam_policy_document.ec2_permissions_boundary.json
}

# -----------------------------------------------------------------------------
# Terraform Execution IAM Role & Region-Scoped / IAM-Bounded Policy
# -----------------------------------------------------------------------------

data "aws_iam_policy_document" "terraform_execution_assume_role" {
  statement {
    sid     = "AllowAdminAssumeRole"
    effect  = "Allow"
    actions = ["sts:AssumeRole"]

    principals {
      type        = "AWS"
      identifiers = [var.admin_principal_arn]
    }
  }
}

resource "aws_iam_role" "terraform_execution" {
  name               = "${var.project_name}-terraform-execution-role"
  assume_role_policy = data.aws_iam_policy_document.terraform_execution_assume_role.json

  tags = {
    Name        = "${var.project_name}-terraform-execution-role"
    Environment = "Dev"
  }
}

data "aws_iam_policy_document" "terraform_execution_permissions" {
  # Allow listing state objects only under environment prefixes.
  statement {
    sid     = "ListRemoteStateEnvs"
    effect  = "Allow"
    actions = ["s3:ListBucket"]

    resources = [
      aws_s3_bucket.tfstate.arn,
    ]

    condition {
      test     = "StringLike"
      variable = "s3:prefix"
      values   = ["envs/*"]
    }
  }

  # Allow reading and writing state and lock files under envs/.
  statement {
    sid     = "ReadWriteRemoteStateObjects"
    effect  = "Allow"
    actions = ["s3:GetObject", "s3:PutObject"]

    resources = [
      "${aws_s3_bucket.tfstate.arn}/envs/*",
    ]
  }

  # Restrict deletion strictly to lock files so state files cannot be deleted.
  statement {
    sid     = "DeleteStateLockFilesOnly"
    effect  = "Allow"
    actions = ["s3:DeleteObject"]

    resources = [
      "${aws_s3_bucket.tfstate.arn}/envs/*.tflock",
    ]
  }

  # Scope ALB operations strictly to the configured target region.
  statement {
    sid       = "ManageALBInTargetRegion"
    effect    = "Allow"
    actions   = ["elasticloadbalancing:*"]
    resources = ["*"]

    condition {
      test     = "StringEquals"
      variable = "aws:RequestedRegion"
      values   = [var.aws_region]
    }
  }

  # Scope EC2 operations strictly to the configured target region.
  statement {
    sid       = "ManageEc2InTargetRegion"
    effect    = "Allow"
    actions   = ["ec2:*"]
    resources = ["*"]

    condition {
      test     = "StringEquals"
      variable = "aws:RequestedRegion"
      values   = [var.aws_region]
    }
  }

  # Allow creating EC2 workload roles only when bounded by the EC2 permissions boundary.
  statement {
    sid     = "CreateBoundedEc2WorkloadRoles"
    effect  = "Allow"
    actions = ["iam:CreateRole"]

    resources = [
      "arn:aws:iam::${var.aws_account_id}:role/${var.project_name}-*-ec2-*",
    ]

    condition {
      test     = "StringEquals"
      variable = "iam:PermissionsBoundary"
      values   = [aws_iam_policy.ec2_permissions_boundary.arn]
    }
  }

  # Scope IAM workload role and instance profile management strictly to EC2 workload ARNs
  # (never matching the Terraform execution role itself).
  statement {
    sid    = "ManageEc2WorkloadRolesAndProfiles"
    effect = "Allow"

    actions = [
      "iam:GetRole",
      "iam:DeleteRole",
      "iam:ListRolePolicies",
      "iam:ListAttachedRolePolicies",
      "iam:ListInstanceProfilesForRole",
      "iam:TagRole",
      "iam:UntagRole",
      "iam:CreateInstanceProfile",
      "iam:GetInstanceProfile",
      "iam:DeleteInstanceProfile",
      "iam:AddRoleToInstanceProfile",
      "iam:RemoveRoleFromInstanceProfile",
      "iam:TagInstanceProfile",
      "iam:UntagInstanceProfile",
      "iam:PutRolePolicy",
      "iam:GetRolePolicy",
      "iam:DeleteRolePolicy",
    ]

    resources = [
      "arn:aws:iam::${var.aws_account_id}:role/${var.project_name}-*-ec2-*",
      "arn:aws:iam::${var.aws_account_id}:instance-profile/${var.project_name}-*-ec2-*",
    ]
  }

  # Restrict managed policy attachment strictly to AmazonSSMManagedInstanceCore.
  statement {
    sid    = "AttachSsmCoreToEc2WorkloadRoles"
    effect = "Allow"

    actions = [
      "iam:AttachRolePolicy",
      "iam:DetachRolePolicy",
    ]

    resources = [
      "arn:aws:iam::${var.aws_account_id}:role/${var.project_name}-*-ec2-*",
    ]

    condition {
      test     = "ArnEquals"
      variable = "iam:PolicyARN"
      values   = ["arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore"]
    }
  }

  # Restrict PassRole strictly to EC2 service and bounded EC2 workload roles.
  statement {
    sid     = "PassEc2WorkloadRoleToEc2"
    effect  = "Allow"
    actions = ["iam:PassRole"]

    resources = [
      "arn:aws:iam::${var.aws_account_id}:role/${var.project_name}-*-ec2-*",
    ]

    condition {
      test     = "StringEquals"
      variable = "iam:PassedToService"
      values   = ["ec2.amazonaws.com"]
    }
  }

  # Allow creating the built-in ELB service-linked role once on fresh AWS accounts.
  statement {
    sid     = "CreateAlbServiceLinkedRole"
    effect  = "Allow"
    actions = ["iam:CreateServiceLinkedRole"]

    resources = [
      "arn:aws:iam::${var.aws_account_id}:role/aws-service-role/elasticloadbalancing.amazonaws.com/AWSServiceRoleForElasticLoadBalancing",
    ]

    condition {
      test     = "StringEquals"
      variable = "iam:AWSServiceName"
      values   = ["elasticloadbalancing.amazonaws.com"]
    }
  }

  # Explicitly deny self-escalation or tampering with the execution role, its policy, or the boundary policy.
  statement {
    sid    = "DenySelfAndBoundaryPolicyModification"
    effect = "Deny"

    actions = [
      "iam:AttachRolePolicy",
      "iam:DetachRolePolicy",
      "iam:PutRolePolicy",
      "iam:DeleteRolePolicy",
      "iam:UpdateAssumeRolePolicy",
      "iam:DeleteRole",
      "iam:PutRolePermissionsBoundary",
      "iam:DeleteRolePermissionsBoundary",
      "iam:CreatePolicyVersion",
      "iam:DeletePolicy",
      "iam:DeletePolicyVersion",
      "iam:SetDefaultPolicyVersion",
    ]

    resources = [
      aws_iam_role.terraform_execution.arn,
      "arn:aws:iam::${var.aws_account_id}:policy/${var.project_name}-terraform-execution-policy",
      aws_iam_policy.ec2_permissions_boundary.arn,
    ]
  }

  # Prevent removing or replacing the permissions boundary on any EC2 workload role.
  statement {
    sid    = "DenyBoundaryRemovalOnWorkloadRoles"
    effect = "Deny"

    actions = [
      "iam:DeleteRolePermissionsBoundary",
      "iam:PutRolePermissionsBoundary",
    ]

    resources = [
      "arn:aws:iam::${var.aws_account_id}:role/${var.project_name}-*-ec2-*",
    ]
  }
}

resource "aws_iam_policy" "terraform_execution" {
  name        = "${var.project_name}-terraform-execution-policy"
  description = "Region-scoped, IAM-bounded permissions for Terraform execution role."
  policy      = data.aws_iam_policy_document.terraform_execution_permissions.json
}

resource "aws_iam_role_policy_attachment" "terraform_execution" {
  role       = aws_iam_role.terraform_execution.name
  policy_arn = aws_iam_policy.terraform_execution.arn
}
