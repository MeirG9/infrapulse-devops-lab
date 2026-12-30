from concurrent.futures import ThreadPoolExecutor
import json
from pathlib import Path
import time

import requests

from config_loader import load_targets

CONFIG_PATH = Path(__file__).parent / "targets.yaml"
MAX_PROBE_WORKERS = 10


def check_target(name: str, cfg: dict) -> dict:
    url = cfg.get("url")
    method = cfg.get("method", "GET")
    timeout = cfg.get("timeout", 3)
    expected_status = cfg.get("expected_status", 200)
    start = time.perf_counter()
    try:
        response = requests.request(method, url, timeout=timeout, allow_redirects=False)
        latency_ms = round((time.perf_counter() - start) * 1000, 2)
        return {
            "name": name,
            "url": url,
            "up": response.status_code == expected_status,
            "status_code": response.status_code,
            "latency_ms": latency_ms,
            "error": None,
        }
    except requests.exceptions.Timeout:
        latency_ms = round((time.perf_counter() - start) * 1000, 2)
        return {
            "name": name,
            "url": url,
            "up": False,
            "status_code": None,
            "latency_ms": latency_ms,
            "error": f"Connection Timeout after {timeout}s",
        }
    except requests.exceptions.ConnectionError as err:
        latency_ms = round((time.perf_counter() - start) * 1000, 2)
        return {
            "name": name,
            "url": url,
            "up": False,
            "status_code": None,
            "latency_ms": latency_ms,
            "error": f"Connection error: {err}",
        }
    except requests.exceptions.RequestException as err:
        latency_ms = round((time.perf_counter() - start) * 1000, 2)
        return {
            "name": name,
            "url": url,
            "up": False,
            "status_code": None,
            "latency_ms": latency_ms,
            "error": f"Request error: {err}",
        }


def check_all_targets(services: dict) -> list[dict]:
    enabled_targets = [
        (name, cfg) for name, cfg in services.items() if cfg.get("enabled", True)
    ]
    if not enabled_targets:
        return []

    max_workers = min(len(enabled_targets), MAX_PROBE_WORKERS)
    with ThreadPoolExecutor(max_workers=max_workers) as executor:
        futures = [
            executor.submit(check_target, name, cfg)
            for name, cfg in enabled_targets
        ]
        return [future.result() for future in futures]


if __name__ == "__main__":
    try:
        services = load_targets(CONFIG_PATH)
        result = check_all_targets(services)
        print(json.dumps(result, indent=2))
    except ValueError as err:
        print(f"Config error: {err}")
