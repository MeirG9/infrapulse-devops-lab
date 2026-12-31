# Module 02: Python Health-Probe Service & `pytest`

A Flask HTTP service that loads HTTP targets from YAML, probes them concurrently with timeouts and latency tracking, and exposes JSON status and Prometheus-compatible metrics. This directory is the single source of truth packaged by Module 03's `Dockerfile`.

## Endpoints
- `GET /health` — liveness check (`200 OK` with UTC timestamp).
- `GET /status` — runs all enabled probes concurrently (`ThreadPoolExecutor`) and returns a JSON report (`200` if all targets are up, `503` if any target is down, `500` if the config file is invalid).
- `GET /metrics` — exposes `infrapulse_target_up{name="..."}` and `infrapulse_target_latency_ms{name="..."}` in Prometheus text format (`500` plain-text error if config is invalid).

## Files
- `targets.yaml` — service definitions (`url`, `method`, `timeout`, `expected_status`, `enabled`).
- `config_loader.py` — safe YAML parsing (`yaml.safe_load`) and schema validation.
- `probe.py` — concurrent HTTP probing logic with timeout and connection error handling.
- `app.py` — Flask app defaulting to `127.0.0.1:18080` with `FLASK_DEBUG=false` for local runs (served by Gunicorn in Module 03).
- `test_probe.py` — unit tests covering config validation, probing, concurrency, and Flask endpoints using `pytest`, `tmp_path`, and `monkeypatch` (no live network calls).
- `requirements.txt` — pinned runtime dependencies (`Flask`, `gunicorn`, `PyYAML`, `requests`, `urllib3`, `Werkzeug`).
- `requirements-dev.txt` — pinned test dependencies (`-r requirements.txt` + `pytest`).

## How to Run & Test
```bash
python3 -m venv .venv
source .venv/bin/activate
pip install -r requirements-dev.txt

# Run unit tests
pytest -v

# Start the service locally (binds 127.0.0.1:18080, debug=false by default)
python3 app.py
```

In another terminal:
```bash
curl -i http://127.0.0.1:18080/health
curl -s http://127.0.0.1:18080/status | python3 -m json.tool
curl -s http://127.0.0.1:18080/metrics
```

## Fault Scenarios Tested
- **Malformed YAML at runtime:** Broke `targets.yaml` indentation while the server was running — `/health` stayed `200 OK` while `/status` returned a structured `500` JSON error instead of crashing. (`/metrics` error handling is covered by unit tests in `test_probe.py`.)
- **DNS failure vs. network timeout:** Compared a non-existent domain (`NXDOMAIN`, ~4ms, verified with `dig`) against an unroutable IP (`10.255.255.1`, hitting the 1s timeout in ~1004ms).
