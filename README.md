# InfraPulse — Hands-On DevOps & AWS Cloud Lab

[![InfraPulse CI](https://github.com/MeirG9/infrapulse-devops-lab/actions/workflows/ci.yml/badge.svg)](https://github.com/MeirG9/infrapulse-devops-lab/actions/workflows/ci.yml)
[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](LICENSE)
![Linux](https://img.shields.io/badge/Linux-Bash%20%7C%20systemd-E95420?logo=ubuntu&logoColor=white)
![Python](https://img.shields.io/badge/Python-3.13%20%7C%20Flask%20%7C%20Boto3-3776AB?logo=python&logoColor=white)
![Docker](https://img.shields.io/badge/Docker-Multi--Stage%20%7C%20Compose-2496ED?logo=docker&logoColor=white)
![Terraform](https://img.shields.io/badge/Terraform-AWS%20IaC-7B42BC?logo=terraform&logoColor=white)
![Ansible](https://img.shields.io/badge/Ansible-AWS%20SSM-EE0000?logo=ansible&logoColor=white)
![Monitoring](https://img.shields.io/badge/Monitoring-Prometheus%20%7C%20Grafana-E6522C?logo=prometheus&logoColor=white)

InfraPulse is a hands-on DevOps project I built to connect the core layers of modern infrastructure into one deployable system: from a Linux backup script with `systemd` and a Python health-probing service, through Docker and GitHub Actions CI/CD with Trivy scanning, to a zero-SSH AWS environment provisioned with Terraform, configured by Ansible over AWS SSM, monitored with Prometheus & Grafana, and checked for orphan cloud costs with Boto3.

Each module works on its own for local testing, and together they deploy end-to-end on AWS.

---

## Architecture

```mermaid
flowchart LR
    DEV["Developer"] -->|"Signed Commit + Push"| GH["GitHub Repo"]
    GH -->|"CI Gate"| CI["GitHub Actions\nshellcheck + pytest + terraform + Trivy"]
    CI -->|"Build & Push (main)"| GHCR["GHCR Image\nghcr.io/meirg9/infrapulse-devops-lab"]

    TF["Terraform\nS3 Native Lock + Bounded IAM Role"] -->|"Provisions VPC, ALB, Private EC2"| VPC_NET

    subgraph VPC_NET["AWS Multi-AZ VPC (10.50.0.0/16 | us-east-1)"]
        ALB["Application Load Balancer\nPublic Subnets (HTTP :80)"]
        NAT["NAT Gateway\nOutbound Internet Only"]
        subgraph EC2["Private EC2 (Ubuntu 24.04 | Zero-SSH | IMDSv2)"]
            APP["infrapulse-probe\nGunicorn :18080 (UID 10001)"]
            NE["node_exporter\npid:host (:9100 internal)"]
            PROM["Prometheus\n127.0.0.1:9090 + alert_rules"]
            GRAF["Grafana\n127.0.0.1:3000"]
        end
    end

    ALB -->|"SG Chaining (:18080 only)"| APP
    APP -->|"Concurrent HTTPS Probes"| NAT
    GHCR -.->|"docker pull via NAT"| APP

    ANS["Ansible\namazon.aws.aws_ssm"] -->|"SSM + S3 Transfer Bucket"| EC2
    OP["Browser"] -.->|"AWS SSM Port Forwarding"| PROM
    OP -.->|"AWS SSM Port Forwarding"| GRAF
    FIN["Boto3 FinOps Auditor"] -->|"Verify Zero Orphan Resources"| VPC_NET
```

---

## Modules at a Glance

| Module | What It Covers | Highlights |
| :--- | :--- | :--- |
| [01 — Linux, Bash & `systemd`](module-01-linux-bash/) | Host checks, backup rotation & scheduling | `set -euo pipefail`, `shellcheck -x`, `find -printf` rotation, non-root `systemd` oneshot + timer |
| [02 — Python Ops Service](module-02-python-ops/) | HTTP health prober & unit tests | Flask (`/health`, `/status`, `/metrics`), concurrent `ThreadPoolExecutor` probes, pinned deps, `pytest` |
| [03 — Docker & Compose](module-03-docker-compose/) | Container hardening & local stack | Multi-stage `python:3.13-slim` build directly from Module 02, `UID 10001`, Gunicorn, Nginx, `internal: true` network |
| [04 — GitHub Actions CI/CD](module-04-git-cicd/) | Automated testing, scanning & publishing | [`ci.yml`](.github/workflows/ci.yml): `shellcheck`, `pytest`, `terraform validate`, Trivy, and GHCR push via ephemeral `GITHUB_TOKEN` |
| [05 — Terraform on AWS](module-05-terraform-aws/) | Modular AWS IaC | `bootstrap/` + `modules/{network,compute}` + `envs/dev/`, S3 native locking, EC2 IAM Permissions Boundary, Multi-AZ VPC, ALB, private EC2 |
| [06 — Ansible, Monitoring & FinOps](module-06-ansible-monitoring/) | Zero-SSH config, observability & cost guard | `amazon.aws.aws_ssm`, idempotent `playbook.yml` (`changed=0`), Prometheus (`15s` interval / `10s` timeout), Grafana via SSM tunnel, `boto3` auditor |

---

## Key Design Choices

- **Zero-SSH & no static AWS keys:** The EC2 instance runs in a private subnet with no public IP and no port `22`. Provisioning, diagnostics, and access to Prometheus/Grafana all go over AWS SSM using short-lived `aws login` / SSO sessions and `allowed_account_ids`.
- **Bounded Terraform IAM role:** The execution role can create and manage only `infrapulse-*-ec2-*` workload roles, requires attaching `infrapulse-ec2-permissions-boundary` on `iam:CreateRole`, restricts `iam:AttachRolePolicy` to `AmazonSSMManagedInstanceCore`, and explicitly denies modifying itself or its policies.
- **Security Group chaining & IMDSv2:** EC2 accepts inbound traffic only on port `18080` from the ALB Security Group (replacing the local Nginx proxy from Module 03) and enforces IMDSv2 (`hop_limit = 1`).
- **Single source of truth for container builds:** Module 03's `Dockerfile` builds directly from `module-02-python-ops/` using a deny-by-default `.dockerignore`, so CI tests the exact code packaged and pushed to GHCR.
- **Concurrent probing under scrape timeout:** Target checks run concurrently via `ThreadPoolExecutor` (worst-case `5s`), staying under Prometheus's explicit `scrape_timeout: 10s` to prevent false `InfraPulseServiceDown` alerts.
- **Native S3 state locking:** Uses Terraform's `use_lockfile = true` with bucket versioning, AES256 encryption, a TLS-only bucket policy, and `s3:DeleteObject` scoped strictly to `*.tflock` files.
- **Loopback-only monitoring UIs:** Prometheus (`127.0.0.1:9090`) and Grafana (`127.0.0.1:3000`) are bound to localhost on EC2 and opened locally over encrypted AWS SSM Port Forwarding.
- **Cost safety by default:** The `dev` environment is designed to spin up for testing and tear down cleanly with `terraform destroy`, followed by [`aws_finops_auditor.py`](module-06-ansible-monitoring/finops/aws_finops_auditor.py) verifying zero leftover EC2, NAT Gateway, ALB, EIP, or EBS resources (`exit 0`).

---

## Troubleshooting & Fault-Injection Log

Every module includes deliberate break-and-fix exercises covering broken permissions, malformed YAML, non-root UID mismatches, CI lint gates, blocked EC2 egress, Terraform drift, Ansible idempotency, and a live `InfraPulseServiceDown` Prometheus alert recovered by Ansible.

See the full breakdown in [`docs/TROUBLESHOOTING.md`](docs/TROUBLESHOOTING.md).

---

## Quick Start

### Run Local Checks (`$0.00`)
```bash
# Module 01: Bash syntax & lint
bash -n module-01-linux-bash/host-guardian.sh
shellcheck -x module-01-linux-bash/host-guardian.sh

# Module 02: Python unit tests
cd module-02-python-ops && python3 -m venv .venv && source .venv/bin/activate
pip install -r requirements-dev.txt && pytest -v

# Module 03: Local Docker Compose stack (builds directly from Module 02)
cd ../module-03-docker-compose && cp .env.example .env && docker compose up -d --build

# Module 05 & 06: Terraform & Ansible validation
cd ../module-05-terraform-aws && terraform fmt -recursive -check
cd ../module-06-ansible-monitoring/ansible && ansible-playbook --syntax-check playbook.yml
```

### Deploy End-to-End on AWS
1. Run `module-05-terraform-aws/bootstrap/` once to create the S3 state bucket, SSM transfer bucket, EC2 IAM Permissions Boundary, and Terraform execution role.
2. Copy `backend.hcl.example` and `terraform.tfvars.example` in `module-05-terraform-aws/envs/dev/`, fill in the bootstrap outputs and your public IP (`/32`), and run:
   ```bash
   terraform init -backend-config=backend.hcl && terraform apply
   ```
3. Copy `inventory.aws_ssm.yml.example` to `inventory.aws_ssm.yml` in `module-06-ansible-monitoring/ansible/`, set `instance_id` and the SSM bucket name, then run:
   ```bash
   export AWS_PROFILE=<your-aws-profile>
   ansible-playbook playbook.yml
   ```
4. Test `http://<alb_dns_name>/health` and `/status`, and open Prometheus/Grafana via `aws ssm start-session` Port Forwarding.
5. Tear down with `terraform destroy` in `envs/dev/` and confirm a clean account:
   ```bash
   python3 module-06-ansible-monitoring/finops/aws_finops_auditor.py --profile <your-aws-profile>
   ```

---

## Security & License

No secrets, state files, or local environment configs are committed. `terraform.tfvars`, `backend.hcl`, `*.tfstate*`, `*.tfplan`, `.env`, `.env.*`, `*.pem`, `*.key`, and `inventory.aws_ssm.yml` are gitignored and provided only as sanitized `*.example` templates. See [SECURITY.md](SECURITY.md) for vulnerability reporting and operational hardening notes.

Released under the [MIT License](LICENSE).
