from pathlib import Path
import time
from types import SimpleNamespace

import pytest
import requests

import app as app_module
from config_loader import load_targets
from probe import check_all_targets, check_target


def test_load_targets_yaml_file(tmp_path: Path) -> None:
    targets_file = tmp_path / "targets.yaml"
    targets_file.write_text(
        """
services:
  google:
    url: "https://www.google.com"
    enabled: true
    method: GET
    timeout: 5
    expected_status: 200
""".strip(),
        encoding="utf-8",
    )
    result = load_targets(targets_file)

    assert "google" in result
    assert result["google"]["url"] == "https://www.google.com"
    assert result["google"]["timeout"] == 5


def test_bad_targets_yaml_file(tmp_path: Path) -> None:
    targets_file = tmp_path / "targets.yaml"
    targets_file.write_text(
        """
services:
  google:
    enabled: true
    method: GET
    timeout: 5
    expected_status: 200
""".strip(),
        encoding="utf-8",
    )
    with pytest.raises(ValueError, match="'url' must be a non-empty string"):
        load_targets(targets_file)


def fake_request(*args, **kwargs) -> SimpleNamespace:
    return SimpleNamespace(status_code=200)


def fake_timeout(*args, **kwargs) -> None:
    raise requests.exceptions.Timeout("timed out")


def test_check_target_success(monkeypatch: pytest.MonkeyPatch) -> None:
    monkeypatch.setattr(requests, "request", fake_request)
    service_google = {
        "url": "https://www.google.com",
        "enabled": True,
        "method": "GET",
        "timeout": 5,
        "expected_status": 200,
    }

    response = check_target("google", service_google)

    assert response["up"] is True
    assert response["status_code"] == 200
    assert response["error"] is None


def test_check_target_timeout(monkeypatch: pytest.MonkeyPatch) -> None:
    monkeypatch.setattr(requests, "request", fake_timeout)
    service_google = {
        "url": "https://www.google.com",
        "enabled": True,
        "method": "GET",
        "timeout": 5,
        "expected_status": 200,
    }

    response = check_target("google", service_google)

    assert response["up"] is False
    assert response["status_code"] is None
    assert "Timeout after 5s" in response["error"]


def test_check_all_targets_runs_concurrently_and_preserves_order(
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    def slow_request(*args, **kwargs) -> SimpleNamespace:
        time.sleep(0.15)
        return SimpleNamespace(status_code=200)

    monkeypatch.setattr(requests, "request", slow_request)
    services = {
        "first": {"url": "https://example.com/1", "enabled": True},
        "disabled": {"url": "https://example.com/skip", "enabled": False},
        "second": {"url": "https://example.com/2", "enabled": True},
        "third": {"url": "https://example.com/3", "enabled": True},
    }

    start = time.perf_counter()
    results = check_all_targets(services)
    elapsed = time.perf_counter() - start

    assert [item["name"] for item in results] == ["first", "second", "third"]
    assert all(item["up"] is True for item in results)
    # Sequential execution would take >= 0.45s; concurrent should stay well under 0.40s.
    assert elapsed < 0.40


def test_health_endpoint() -> None:
    client = app_module.app.test_client()
    response = client.get("/health")

    assert response.status_code == 200
    payload = response.get_json()
    assert payload["status"] == "ok"
    assert "timestamp" in payload


def test_status_endpoint_up_and_down(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch
) -> None:
    targets_file = tmp_path / "targets.yaml"
    targets_file.write_text(
        """
services:
  github:
    url: "https://github.com"
    enabled: true
    expected_status: 200
  google:
    url: "https://www.google.com"
    enabled: true
    expected_status: 200
""".strip(),
        encoding="utf-8",
    )
    monkeypatch.setattr(app_module, "CONFIG_PATH", targets_file)

    client = app_module.app.test_client()

    monkeypatch.setattr(requests, "request", fake_request)
    ok_resp = client.get("/status")
    assert ok_resp.status_code == 200
    assert ok_resp.get_json()["summary"] == {"total": 2, "up": 2, "down": 0}

    monkeypatch.setattr(requests, "request", fake_timeout)
    down_resp = client.get("/status")
    assert down_resp.status_code == 503
    assert down_resp.get_json()["summary"] == {"total": 2, "up": 0, "down": 2}


def test_metrics_endpoint_success_and_broken_config(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch
) -> None:
    targets_file = tmp_path / "targets.yaml"
    targets_file.write_text(
        """
services:
  github:
    url: "https://github.com"
    enabled: true
    expected_status: 200
""".strip(),
        encoding="utf-8",
    )
    monkeypatch.setattr(app_module, "CONFIG_PATH", targets_file)
    monkeypatch.setattr(requests, "request", fake_request)

    client = app_module.app.test_client()
    ok_resp = client.get("/metrics")
    ok_body = ok_resp.get_data(as_text=True)

    assert ok_resp.status_code == 200
    assert 'infrapulse_target_up{name="github"} 1' in ok_body
    assert 'infrapulse_target_latency_ms{name="github"}' in ok_body

    # Break targets.yaml and verify /metrics returns full error text (not just "error").
    targets_file.write_text("services:\n  broken: [invalid", encoding="utf-8")
    err_resp = client.get("/metrics")
    err_body = err_resp.get_data(as_text=True)

    assert err_resp.status_code == 500
    assert err_body.startswith("error: Failed loading config")
