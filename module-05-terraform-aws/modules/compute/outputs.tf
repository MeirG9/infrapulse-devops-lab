output "alb_dns_name" {
  description = "Public DNS name of the Application Load Balancer."
  value       = aws_lb.this.dns_name
}

output "instance_id" {
  description = "ID of the private EC2 application instance (used for SSM sessions and Ansible)."
  value       = aws_instance.app.id
}

output "instance_private_ip" {
  description = "Private IPv4 address of the EC2 application instance."
  value       = aws_instance.app.private_ip
}

output "ec2_security_group_id" {
  description = "ID of the security group attached to the EC2 instance."
  value       = aws_security_group.ec2.id
}