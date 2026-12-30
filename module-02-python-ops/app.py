import os
from datetime import datetime, timezone
from pathlib import Path

from flask import Flask, Response, jsonify

from config_loader import load_targets
from probe import check_all_targets

app = Flask(__name__)

CONFIG_PATH = Path(os.getenv("TARGETS_CONFIG_PATH", Path(__file__).parent / "targets.yaml"))


def _escape_label(value: str) -> str:
    return value.replace("\\", "\\\\").replace('"', '\\"').replace("\n", "\\n")


@app.route("/health")
def health():
    payload = {
        "timestamp": datetime.now(timezone.utc).isoformat(),
        "status": "ok",
    }
    return jsonify(payload), 200


@app.route("/status")
def status():
    try:
        services = load_targets(CONFIG_PATH)
    except ValueError as err:
        return jsonify({"error": str(err)}), 500

    result = check_all_targets(services)
    up = sum(1 for item in result if item["up"])
    down = len(result) - up

    payload = {
        "timestamp": datetime.now(timezone.utc).isoformat(),
        "summary": {"total": len(result), "up": up, "down": down},
        "targets": result,
    }

    status_code = 200 if down == 0 else 503
    return jsonify(payload), status_code


@app.route("/metrics")
def metrics():
    try:
        services = load_targets(CONFIG_PATH)
    except ValueError as err:
        return Response(f"error: {err}\n", status=500, mimetype="text/plain")

    result = check_all_targets(services)
    lines = [
        "# HELP infrapulse_target_up Whether the probed target matched expected HTTP status (1 = up, 0 = down).",
        "# TYPE infrapulse_target_up gauge",
        "# HELP infrapulse_target_latency_ms HTTP probe round-trip latency in milliseconds.",
        "# TYPE infrapulse_target_latency_ms gauge",
    ]
    for item in result:
        label = _escape_label(item["name"])
        up_value = 1 if item["up"] else 0
        lines.append(f'infrapulse_target_up{{name="{label}"}} {up_value}')
        lines.append(f'infrapulse_target_latency_ms{{name="{label}"}} {item["latency_ms"]}')
    body = "\n".join(lines) + "\n"
    return Response(body, status=200, mimetype="text/plain; version=0.0.4; charset=utf-8")


if __name__ == "__main__":
    host = os.getenv("FLASK_HOST", "127.0.0.1")
    port = int(os.getenv("FLASK_PORT", "18080"))
    debug_mode = os.getenv("FLASK_DEBUG", "false").lower() == "true"
    app.run(host=host, port=port, debug=debug_mode)
