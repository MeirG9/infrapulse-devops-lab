# Troubleshooting & Fault-Injection Log

While building InfraPulse, I deliberately broke each layer to practice real debugging workflows (logs, exit codes, networking tools, drift, and alerting) instead of only testing the happy path. Below is a summary of each scenario.

## Module 01 — Linux, Bash & `systemd`
- **Permission failure on backup directory:** Changed the backup target folder to `0555` (read/execute only). The `systemd` oneshot unit exited with `status=1/FAILURE`. Diagnosed via `systemctl status`, `journalctl -u devops-lab-guardian.service | grep -i error`, and `stat`. Fixed permissions to `0775` and verified `status=0/SUCCESS`.
- **Port conflict & network checks:** Bound a temporary Python HTTP listener on the checked port to practice locating owning PIDs with `ss -tulnp` and verifying DNS/HTTP status with `dig` and `curl`.

## Module 02 — Python Health Probe
- **Broken YAML at runtime:** Introduced invalid YAML indentation into `targets.yaml` while Flask was running. Verified `/health` stayed `200 OK` (liveness decoupled from config) while `/status` returned a structured `500` error caught by `yaml.YAMLError`.
- **DNS failure vs. blackhole timeout:** Compared a non-existent domain (`NXDOMAIN` in ~4ms, confirmed with `dig`) against an unroutable IP (`10.255.255.1` hitting the 1-second timeout in ~1004ms) to distinguish fast DNS failures from firewall/routing drops.
- **Follow-up code-review hardening:** Fixed `/metrics` error serialization on malformed config (returning plain-text error details instead of iterating a `dict` key), added endpoint unit tests, and switched `check_all_targets` to `ThreadPoolExecutor` (per-request `5s` connect/read timeout) so slow targets do not stack sequentially past Prometheus's `10s` scrape timeout.

## Module 03 — Docker & Docker Compose
- **Broken container networking:** Disconnected `app` from `frontend_net` while `proxy` remained connected. Confirmed Nginx failed to resolve `app` via Docker's embedded DNS, inspected with `docker network inspect`, and restored connectivity.
- **Non-root bind-mount permissions:** Mounted a `root`-owned host directory into a container running as `appuser` (`UID 10001`). Hit `Permission denied` because the host OS did not know the username `appuser`. Verified numeric UIDs with `docker compose exec app id` and `ls -ldn`, then fixed with `chown 10001:10001`.

## Module 04 — Git & GitHub Actions CI
- **3-way merge conflict (local Git lab):** Created two diverging branches editing the same configuration line, merged both into `main`, and resolved the conflict markers manually from the CLI.
- **CI failure blocking Docker build:** An initial CI run failed in `lint-and-test` on `shellcheck` warnings (`SC1090` for dynamic `. "$CONFILE"` and `SC2012` for parsing `ls`), which stopped `build-and-push` via job dependencies. Fixed using `# shellcheck source=...`, `find -printf`, and `docker/metadata-action` for lowercase GHCR image naming.

## Module 05 — Terraform & AWS
- **Private EC2 egress blocked:** Removed the `ec2_all_outbound` Security Group rule and ran `curl` inside the private EC2 via `aws ssm send-command`, observing `exit 28` (connection timed out). Restored the rule via Terraform and verified `HTTP/2 200` in `54ms`.
- **Managed drift vs. shadow resource:** Tested adding a manual Security Group rule in AWS (ignored by Terraform because it is outside state) versus deleting a Terraform-managed ingress rule (`ec2_from_alb`), which `terraform plan` detected during refresh and `terraform apply` recreated.
- **Follow-up code-review hardening:** Replaced the broad `role/infrapulse-*` wildcard in `bootstrap/main.tf` with a narrowed `infrapulse-*-ec2-*` prefix, explicit self-`Deny`, `iam:PolicyARN` restriction, and a mandatory EC2 IAM Permissions Boundary to close both self-escalation and `PassRole`-to-EC2 escalation ([details & tradeoffs](../module-05-terraform-aws/README.md#iam-escalation-prevention--tradeoffs)).

## Module 06 — Ansible SSM & Prometheus Alerting
- **Idempotency & APT cache trap:** Adding the Docker APT repo (`deb822_repository`) after an initial `apt` task with `cache_valid_time: 3600` would skip the second cache update on a fresh host. Fixed by adding `register: docker_repo` and `update_cache: "{{ docker_repo.changed }}"`, achieving clean first-run installation (`changed=5`) and repeat-run idempotency (`ok=8 changed=0 failed=0`).
- **Live service outage & manual declarative recovery:** Stopped `infrapulse-probe` on the private EC2 via Ansible, observed `InfraPulseServiceDown` (`severity: critical`) fire in the Prometheus UI via SSM Port Forwarding after `30s` (Alertmanager notification routing is omitted in this short-lived lab), then manually re-ran `ansible-playbook playbook.yml` (`changed=1`) to restore the container and clear alerts back to `[]`.
- **Follow-up code-review hardening:** Added `pull: always` and service-scoped Ansible handlers to `playbook.yml` so new GHCR `:latest` digests are pulled and bind-mounted config file updates recreate affected containers (avoiding stale inodes while preserving `changed=0` on unchanged reruns), and provisioned the Grafana Prometheus datasource and `InfraPulse Overview` dashboard as code.
