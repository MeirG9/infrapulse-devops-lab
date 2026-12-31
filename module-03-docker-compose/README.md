# Module 03: Hardened Docker Image & Compose Stack

Packages the Module 02 Python probe directly from `../module-02-python-ops` (single source of truth) into a multi-stage, non-root Docker image served by Gunicorn behind an Nginx reverse proxy, alongside an isolated internal network and volume demo.

## Highlights
- **Single source of truth:** `Dockerfile` builds from the repository root context (`context: ..` in Compose, `context: .` in CI) using the root allowlist `.dockerignore`, copying only the runtime files from `module-02-python-ops/`.
- **Multi-stage `Dockerfile`:** Installs pinned dependencies into `/opt/venv` in a `builder` stage and copies only `/opt/venv` and the application files into a `python:3.13-slim` runtime image.
- **Non-root container:** Runs as `appuser` (`UID 10001`) with `no-new-privileges=true`.
- **Healthcheck & WSGI:** Runs under `gunicorn` (2 workers) with a Python `urllib` `HEALTHCHECK` against `/health`.
- **Network separation:** `proxy` and `app` share `frontend_net`, while `app` and `redis` share `backend_net` (`internal: true`, no outbound internet access). `proxy` waits for `app` via `condition: service_healthy`.
- **Note on `redis`:** The probe app does not connect to Redis; `redis` is included intentionally in this local Compose lab as a standalone backend workload to practice `internal: true` network isolation and persistent named volumes (`redis_data`).

## Files
- `Dockerfile` — multi-stage build definition targeting `module-02-python-ops/`.
- `../.dockerignore` — deny-by-default allowlist restricting build context to runtime files only.
- `docker-compose.yaml` — 3-service local stack (`proxy`, `app`, `redis`) with log rotation (`x-logging`) and `redis_data` volume.
- `nginx.conf` — reverse proxy config mounted read-only to `/etc/nginx/conf.d/default.conf`.
- `.env.example` — environment variable template (copy to `.env`).

## How to Run Locally
```bash
cp .env.example .env

# Validate compose config
docker compose config -q

# Build and start
docker compose up -d --build
docker compose ps

# Verify through Nginx reverse proxy
curl -i http://127.0.0.1:18080/health
curl -s http://127.0.0.1:18080/status | python3 -m json.tool

# Tear down
docker compose down
```

## Fault Scenarios Tested
- **Network isolation break:** Disconnected `app` from `frontend_net`, observed Nginx fail to resolve `app` via Docker's embedded DNS, inspected with `docker network inspect`, and reconnected it.
- **Non-root bind-mount permissions:** Mounted a `root`-owned host folder into the container (`UID 10001`), hit `Permission denied`, verified UID mismatch with `id` and `ls -ldn`, and fixed ownership numerically (`chown 10001:10001`).
