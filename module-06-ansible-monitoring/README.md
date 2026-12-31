# Module 06: Ansible over AWS SSM, Prometheus/Grafana & Boto3 FinOps

Configures the private EC2 instance from Module 05 without SSH using Ansible's `amazon.aws.aws_ssm` connection plugin, deploys `infrapulse-probe` alongside Prometheus, Node Exporter, and a pre-provisioned Grafana stack, and provides a standalone Python `boto3` auditor to catch forgotten billable AWS resources.

## Structure
```text
module-06-ansible-monitoring/
├── ansible/
│   ├── ansible.cfg                         # Points to inventory.aws_ssm.yml
│   ├── requirements.txt                    # Pinned ansible / boto3 control-node dependencies
│   ├── inventory.aws_ssm.yml.example       # Template (real inventory.aws_ssm.yml is gitignored)
│   ├── playbook.yml                        # Idempotent Docker + Compose + Grafana provisioning + handlers
│   ├── files/
│   │   └── infrapulse-dashboard.json       # Pre-provisioned Grafana dashboard (probe + host metrics)
│   └── templates/
│       ├── docker-compose.yml.j2           # 4 services, log rotation, loopback-only monitoring ports
│       ├── targets.yaml.j2                 # Cloud-reachable public HTTP probe targets
│       ├── prometheus.yml.j2               # 15s scrape interval, 10s scrape timeout
│       ├── alert_rules.yml.j2              # InfraPulseServiceDown (30s) & InfraPulseTargetDown (1m)
│       ├── grafana-datasource.yml.j2       # Auto-provisioned Prometheus datasource
│       └── grafana-dashboards.yml.j2       # Grafana file-based dashboard provider
└── finops/
    ├── requirements.txt                    # Pinned boto3 / botocore
    └── aws_finops_auditor.py               # Scans EC2, NAT GW, ALB, unassociated EIPs, orphan EBS (configured region)
```

## Key Details
- **Zero-SSH provisioning:** Ansible connects via AWS SSM and transfers files through the private S3 bucket created in Module 05 `bootstrap/` (auto-expiring after 1 day).
- **Idempotent updates & safe config reloads:** `docker_compose_v2` uses `pull: always` so newer `:latest` digests published to GHCR are pulled automatically, while service-scoped Ansible `handlers` recreate `infrapulse-probe`, `prometheus`, or `grafana` whenever a bind-mounted config file changes (avoiding the single-file bind-mount stale-inode issue without breaking `changed=0` on unchanged reruns).
- **Grafana provisioning as code:** Grafana starts with the Prometheus datasource (`http://prometheus:9090`) and the `InfraPulse Overview` dashboard (service health, target availability, probe latency, and EC2 CPU/memory) already provisioned via read-only directory mounts — no manual UI clicks required.
- **Scrape timing alignment & alerting scope:** Targets are probed concurrently (`ThreadPoolExecutor`, per-request `5s` connect/read timeout) while Prometheus explicitly sets `scrape_timeout: 10s` and `scrape_interval: 15s`, avoiding stacked sequential timeouts that can trigger false `InfraPulseServiceDown` alerts. Alert rules are evaluated and inspected in the Prometheus UI (Alertmanager notification routing is intentionally omitted for this short-lived dev lab).
- **Loopback-only monitoring:** Prometheus (`127.0.0.1:9090`) and Grafana (`127.0.0.1:3000`) are bound to localhost and accessed via AWS SSM Port Forwarding.
- **Host metrics:** `node_exporter` runs with `pid: host` and read-only mounts of `/proc`, `/sys`, and `/` to measure the EC2 host.

## How to Run

### 1. Setup local environment
```bash
python3 -m venv .venv
source .venv/bin/activate
pip install -r ansible/requirements.txt
ansible-galaxy collection install amazon.aws community.docker
# Requires AWS Session Manager Plugin installed on the control node
```

### 2. Provision EC2 via SSM
```bash
cd ansible
cp inventory.aws_ssm.yml.example inventory.aws_ssm.yml   # Set instance_id and SSM bucket name
export AWS_PROFILE=<your-profile>

ansible-playbook --syntax-check playbook.yml
ansible infrapulse_ec2 -m ping
ansible-playbook playbook.yml

# Verify idempotency (expected: changed=0 when no image digest or config changed)
ansible-playbook playbook.yml
```

### 3. Access Prometheus & Grafana via SSM Port Forwarding
```bash
# Forward EC2 127.0.0.1:9090 -> local port 19090 (use 3000 -> 13000 for Grafana)
aws ssm start-session --profile <your-profile> \
  --target <INSTANCE_ID> \
  --document-name AWS-StartPortForwardingSession \
  --parameters '{"portNumber":["9090"],"localPortNumber":["19090"]}'
```

### 4. Run FinOps Audit after `terraform destroy`
```bash
cd ../finops
pip install -r requirements.txt
python3 aws_finops_auditor.py --profile <your-profile>
echo "Exit code: $?"   # 0 = clean account, 1 = active/orphan resources found, 2 = auth error
```

## Fault Scenarios Tested
- **Idempotency check:** Re-ran `playbook.yml` immediately after initial provisioning and verified `changed=0 failed=0`.
- **Live outage & manual declarative recovery:** Stopped `infrapulse-probe` on EC2 via Ansible, watched `InfraPulseServiceDown` (`severity: critical`) fire in the Prometheus UI over SSM Port Forwarding, then manually re-ran `ansible-playbook playbook.yml` (`changed=1`) to recreate the container and clear the alert back to `[]`.
