# Security Policy

## Reporting a Vulnerability

If you discover a security issue in this repository, please report it privately via GitHub Security Advisories (**Security → Report a vulnerability**) rather than opening a public issue.

## Operational Security Notes

- Never commit real environment or state files: `terraform.tfvars`, `backend.hcl`, `*.tfstate*`, `*.tfplan`, `.env`, `.env.*`, `*.pem`, `*.key`, and `inventory.aws_ssm.yml` are gitignored and provided only as sanitized `*.example` templates.
- AWS access is designed around short-lived `aws login` / SSO sessions, a region-scoped, IAM-bounded Terraform execution role with an EC2 IAM permissions boundary, `allowed_account_ids`, and AWS SSM (no static IAM keys or port `22`).
- Prometheus (`127.0.0.1:9090`) and Grafana (`127.0.0.1:3000`) are bound to localhost on the private EC2 instance and accessed over encrypted AWS SSM Port Forwarding.
- The lab ALB listens on HTTP (`:80`) for short-lived testing without a domain; attach an ACM certificate and HTTPS (`:443`) listener before exposing any workload publicly.
