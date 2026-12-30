# ==============================================================================
# Network Layer
# ==============================================================================

module "network" {
  source = "../../modules/network"

  project_name       = var.project_name
  environment        = var.environment
  enable_nat_gateway = var.enable_nat_gateway
}

# ==============================================================================
# Compute & Load Balancing Layer
# ==============================================================================

module "compute" {
  source = "../../modules/compute"

  project_name                 = var.project_name
  environment                  = var.environment
  vpc_id                       = module.network.vpc_id
  public_subnet_ids            = module.network.public_subnet_ids
  private_subnet_id            = module.network.private_subnet_ids[0]
  allowed_ingress_cidrs        = var.allowed_ingress_cidrs
  ssm_bucket_arn               = var.ssm_bucket_arn
  ec2_permissions_boundary_arn = var.ec2_permissions_boundary_arn
}