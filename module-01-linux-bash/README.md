# Module 01: Linux, Bash Automation & `systemd`

A lightweight host health-check and backup utility built with strict Bash (`set -euo pipefail`) and scheduled via a non-root `systemd` oneshot service and timer.

## What It Does
- Checks root disk usage (`df`) and available memory (`free`) against configurable thresholds.
- Verifies that a local service port is listening (`ss`) and responds to HTTP (`curl`).
- Archives a target directory into timestamped `.tar.gz` backups and rotates old archives using `find -printf` (keeping the latest `N` backups).
- Logs everything with timestamps to both `stdout`/`stderr` (for `journald`) and a log file.

## Files
- `guardian.conf` — thresholds, paths, and health-check target.
- `host-guardian.sh` — main script (passes `shellcheck -x`).
- `systemd/devops-lab-guardian.service` — `Type=oneshot` unit running as a non-root user.
- `systemd/devops-lab-guardian.timer` — runs the service 1 minute after boot and every 5 minutes after.

## How to Run Locally
```bash
# Create local runtime directories (ignored by git)
mkdir -p ../sandbox/logs ../sandbox/backups

# Lint & syntax check
bash -n host-guardian.sh
shellcheck -x host-guardian.sh

# Run once
chmod +x host-guardian.sh
./host-guardian.sh
```

To install as a `systemd` timer, update `User`, `Group`, and paths in `systemd/devops-lab-guardian.service`, copy both unit files to `/etc/systemd/system/`, then run:
```bash
sudo systemctl daemon-reload
sudo systemctl enable --now devops-lab-guardian.timer
journalctl -u devops-lab-guardian.service -n 30
```

## Fault Scenarios Tested
- **Broken permissions:** Set the backup directory to `0555`, verified the service failed cleanly with `status=1/FAILURE`, diagnosed via `systemctl status`, `journalctl`, and `stat`, then restored `0775`.
- **Port conflict:** Bound a test listener on the target port and practiced identifying the owning process with `ss -tulnp` and verifying DNS/HTTP behavior with `dig` and `curl`.
