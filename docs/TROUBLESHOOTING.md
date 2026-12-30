# Troubleshooting & Fault-Injection Notes

Each module includes break-and-fix exercises focused on real debugging signals (exit codes, `journalctl`, socket inspection, DNS vs. timeout latency, Terraform state refresh, Ansible idempotency, and Prometheus alerts).

## Module 01 — Linux, Bash & `systemd`
- Permission failure on backup directory: Set the backup directory to `0555` (read/execute only). The `systemd` oneshot unit exited with `status=1/FAILURE`. Diagnosed with `systemctl status`, `journalctl -u devops-lab-guardian.service | grep -i error`, and `stat`, then restored `0775` and verified `status=0/SUCCESS`.
- Port conflict & network checks: Bound a temporary Python HTTP listener on the checked port, located the owning PID with `ss -tulnp`, and verified DNS and HTTP behavior with `dig` and `curl`.

## Module 02 — Python Health Probe
- Malformed YAML at runtime: Broke `targets.yaml` indentation while Flask was running. Confirmed `/health` stayed `200 OK` (liveness decoupled from target config) while `/status` returned a `500` JSON error and `/metrics` returned a plain-text `500` error instead of crashing.
- DNS failure vs. blackhole timeout: Compared a non-existent domain (`NXDOMAIN`, failing in ~4ms, verified with `dig`) against an unroutable IP (`10.255.255.1`, hitting the 1-second timeout in ~1004ms) to distinguish fast DNS errors from dropped packets.
- Scrape timeout prevention: Sequential probing across multiple targets with `5s` timeouts could exceed Prometheus's `10s` scrape timeout and trigger a false service-down alert. Switching `check_all_targets` to `ThreadPoolExecutor` keeps worst-case scrape duration bounded by the slowest single target (`5s`).

## Module 03 — Docker & Docker Compose
- Broken container networking: Disconnected `app` from `frontend_net` while `proxy` remained connected. Observed Nginx fail to resolve `app` over Docker's embedded DNS, inspected the bridge with `docker network inspect`, and reconnected the container.
- Non-root bind-mount permissions: Mounted a `root`-owned host directory into a container running as `appuser` (`UID 10001`). Hit `Permission denied` because the host did not map that username, checked numeric UIDs with `docker compose exec app id` and `ls -ldn`, and fixed ownership with `chown 10001:10001`.

## Module 04 — GitHub Actions CI/CD
- CI gate blocking image builds: Confirmed `shellcheck -x` warnings (`SC1090` on dynamic `source` and `SC2012` on parsing `ls`) fail `lint-and-test` and prevent `build-and-push` via `needs: [lint-and-test, security-scan]`. Fixed with a `# shellcheck source=...` directive, `find -printf`, and `docker/metadata-action` for lowercase GHCR image tags.

## Module 05 — Terraform & AWS
- Blocked egress on private EC2: Removed `ec2_all_outbound` from the EC2 Security Group and ran `curl` inside the private instance via `aws ssm send-command`, observing `exit 28` (connection timed out). Restored the rule via Terraform and confirmed `HTTP/2 200`.
- Managed drift vs. unmanaged rule: Compared adding a manual Security Group rule in AWS (outside Terraform state) against deleting a Terraform-managed ingress rule (`ec2_from_alb`), which `terraform plan` caught on refresh and `terraform apply` recreated.

## Module 06 — Ansible SSM & Prometheus Alerting
- Idempotency & APT cache refresh: Adding the Docker APT repository (`deb822_repository`) after an earlier `apt` task with `cache_valid_time: 3600` can skip refreshing the package index on a fresh host. Fixed by registering `docker_repo` and passing `update_cache: "{{ docker_repo.changed }}"`, achieving `changed=0` on repeat runs.
- Live outage & recovery: Stopped `infrapulse-probe` on the private EC2 via Ansible, observed `InfraPulseServiceDown` (`severity: critical`) fire in Prometheus over SSM Port Forwarding after `30s`, then re-ran `ansible-playbook playbook.yml` (`changed=1`) to restore the container and clear the alert.
