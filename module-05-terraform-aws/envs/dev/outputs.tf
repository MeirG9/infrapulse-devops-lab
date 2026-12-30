output "vpc_id" {
  description = "ID of the deployed dev VPC."
  value       = module.network.vpc_id
}

output "alb_dns_name" {
  description = "Public DNS name of the Application Load Balancer."
  value       = module.compute.alb_dns_name
}

output "instance_id" {
  description = "EC2 instance ID for AWS SSM sessions and Ansible inventory."
  value       = module.compute.instance_id
}

output "instance_private_ip" {
  description = "Private IPv4 address of the EC2 application instance."
  value       = module.compute.instance_private_ip
}