from pathlib import Path
import yaml, json

CONFIG_PATH = Path(__file__).parent / "targets.yaml"


def load_targets(path: Path) -> dict:
    try:
        with path.open("r", encoding="utf-8") as file:
            data = yaml.safe_load(file) or {}
    except (OSError, yaml.YAMLError) as err:
        raise ValueError(f"Failed loading config from {path}: {err}") from err

    if not isinstance(data, dict):
        raise ValueError("Invalid config: root element must be a mapping")

    services = data.get("services")
    if not isinstance(services, dict) or not services:
        raise ValueError("Invalid config: 'services' must be a non-empty mapping")

    for name, cfg in services.items():
        if not isinstance(cfg, dict):
            raise ValueError(f"Invalid config for '{name}': service must be a mapping")

        url = cfg.get("url")
        if not isinstance(url, str) or not url.strip():
            raise ValueError(f"Invalid config for '{name}': 'url' must be a non-empty string")

    return services


if __name__ == "__main__":
    try:
        services = load_targets(CONFIG_PATH)
        formatted_json = json.dumps(services, indent=2)
        print(formatted_json)
    except ValueError as err:
        print(f"Config error: {err}")