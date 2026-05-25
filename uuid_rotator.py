#!/usr/bin/env python3

"""Xray UUID Rotator v2."""

import json
import logging
import os
import subprocess
import time
import uuid
from datetime import datetime
from typing import Any, Dict, List

import requests
import urllib3

APP_NAME = "Xray UUID Rotator"
APP_VERSION = "2.0.0"

CONFIG_FILE = "/etc/uuid_rotator/config.json"
HISTORY_FILE = "/var/lib/uuid_rotator/history.json"
STATE_FILE = "/var/lib/uuid_rotator/state.json"
LOG_FILE = "/var/log/uuid_rotator.log"

DEFAULT_CONFIG: Dict[str, Any] = {
    "check_interval": 300,
    "threshold": 1.0,
    "verify_ssl": False,
    "rotate_on_depletion_only": True,
    "restart_xray": True,
    "xray_service": "xray",
    "request_timeout": 20,
}

log = logging.getLogger(APP_NAME)


def ensure_parent_dir(path: str) -> None:
    os.makedirs(os.path.dirname(path), exist_ok=True)


def configure_logging() -> None:
    ensure_parent_dir(LOG_FILE)

    formatter = logging.Formatter("%(asctime)s [%(levelname)s] %(message)s")
    file_handler = logging.FileHandler(LOG_FILE)
    file_handler.setFormatter(formatter)
    stream_handler = logging.StreamHandler()
    stream_handler.setFormatter(formatter)

    log.setLevel(logging.INFO)
    log.handlers.clear()
    log.addHandler(file_handler)
    log.addHandler(stream_handler)
    log.propagate = False


def load_json_file(path: str, default: Any) -> Any:
    if not os.path.exists(path):
        return default

    with open(path, "r", encoding="utf-8") as file_handle:
        return json.load(file_handle)


def save_json_file(path: str, payload: Any) -> None:
    ensure_parent_dir(path)
    with open(path, "w", encoding="utf-8") as file_handle:
        json.dump(payload, file_handle, indent=2, ensure_ascii=False)


def load_config() -> Dict[str, Any]:
    config = dict(DEFAULT_CONFIG)
    config.update(load_json_file(CONFIG_FILE, {}))
    return config


def format_bytes(value: int) -> str:
    units = ["B", "KB", "MB", "GB", "TB", "PB"]
    size = float(value)

    for unit in units:
        if size < 1024 or unit == units[-1]:
            return f"{size:.2f} {unit}"
        size /= 1024

    return f"{value} B"


class PanelAPI:
    def __init__(self, config: Dict[str, Any]) -> None:
        self.base_url = config["panel_url"].rstrip("/")
        self.username = config["username"]
        self.password = config["password"]
        self.timeout = int(config.get("request_timeout", 20))

        self.session = requests.Session()
        self.session.verify = bool(config.get("verify_ssl", False))
        self.login()

    def login(self) -> None:
        response = self.session.post(
            f"{self.base_url}/login",
            data={"username": self.username, "password": self.password},
            timeout=self.timeout,
        )
        response.raise_for_status()

        payload = response.json()
        if not payload.get("success"):
            raise RuntimeError(f"Panel login failed: {payload}")

        log.info("Panel login successful.")

    def get_inbounds(self) -> List[Dict[str, Any]]:
        response = self.session.get(
            f"{self.base_url}/panel/api/inbounds/list",
            timeout=self.timeout,
        )
        response.raise_for_status()

        payload = response.json()
        if not payload.get("success"):
            raise RuntimeError(f"Failed to fetch inbounds: {payload}")

        return payload.get("obj", [])

    def update_client(
        self,
        inbound_id: int,
        client_uuid: str,
        new_settings: Dict[str, Any],
    ) -> Dict[str, Any]:
        response = self.session.post(
            f"{self.base_url}/panel/api/inbounds/updateClient/{client_uuid}",
            json={"id": inbound_id, "settings": json.dumps(new_settings)},
            timeout=self.timeout,
        )
        response.raise_for_status()

        payload = response.json()
        if not payload.get("success"):
            raise RuntimeError(f"Failed to update client: {payload}")

        return payload


def extract_clients(inbound: Dict[str, Any]) -> List[Dict[str, Any]]:
    try:
        settings = json.loads(inbound.get("settings", "{}"))
    except json.JSONDecodeError:
        settings = {}

    clients = settings.get("clients", [])
    client_stats = {
        stat.get("email", ""): stat for stat in inbound.get("clientStats", [])
    }

    extracted: List[Dict[str, Any]] = []
    for client in clients:
        email = client.get("email", "")
        stats = client_stats.get(email, {})
        up = int(stats.get("up", 0) or 0)
        down = int(stats.get("down", 0) or 0)
        total = int(stats.get("total", 0) or 0)

        extracted.append(
            {
                "id": client.get("id", ""),
                "email": email,
                "display_name": email or client.get("id", "unnamed-client"),
                "up": up,
                "down": down,
                "total": total,
                "used": up + down,
                "client_obj": client,
            }
        )

    return extracted


def client_state_key(inbound: Dict[str, Any], client: Dict[str, Any]) -> str:
    identity = client.get("email") or client.get("id") or "unknown-client"
    return f"{inbound.get('id', 'unknown-inbound')}::{identity}"


def should_rotate_client(client: Dict[str, Any], config: Dict[str, Any]) -> bool:
    total = client["total"]
    if total <= 0:
        return False

    if config.get("rotate_on_depletion_only", True):
        return client["used"] >= total

    threshold = float(config.get("threshold", 1.0))
    ratio = client["used"] / total
    return ratio >= threshold


def should_reset_rotation_lock(
    previous_rotation: Dict[str, Any],
    client: Dict[str, Any],
) -> bool:
    previous_total = int(previous_rotation.get("total_bytes", 0))
    previous_used = int(previous_rotation.get("used_bytes", 0))

    total_changed = previous_total != client["total"]
    usage_dropped = client["used"] < previous_used
    no_longer_depleted = client["used"] < client["total"]

    return total_changed or usage_dropped or no_longer_depleted


def rotate_uuid(
    api: PanelAPI,
    inbound: Dict[str, Any],
    client: Dict[str, Any],
    history: List[Dict[str, Any]],
) -> Dict[str, Any]:
    old_uuid = client["id"]
    new_uuid = str(uuid.uuid4())

    new_client = dict(client["client_obj"])
    new_client["id"] = new_uuid
    new_settings = {"clients": [new_client]}

    api.update_client(inbound["id"], old_uuid, new_settings)

    record = {
        "time": datetime.now().strftime("%Y-%m-%d %H:%M:%S"),
        "email": client["email"],
        "inbound": inbound.get("remark", str(inbound.get("id", "unknown"))),
        "old_uuid": old_uuid,
        "new_uuid": new_uuid,
        "used_bytes": client["used"],
        "total_bytes": client["total"],
    }
    history.append(record)
    save_json_file(HISTORY_FILE, history)

    log.info(
        "Rotated UUID for %s on %s: %s -> %s (%s / %s used).",
        client["display_name"],
        record["inbound"],
        old_uuid,
        new_uuid,
        format_bytes(client["used"]),
        format_bytes(client["total"]),
    )

    return record


def restart_xray(config: Dict[str, Any]) -> None:
    if not config.get("restart_xray", True):
        return

    service_name = config.get("xray_service", "xray")
    log.info("Restarting Xray service: %s", service_name)

    try:
        subprocess.run(
            ["systemctl", "restart", service_name],
            check=True,
            capture_output=True,
            text=True,
        )
        log.info("Xray service restarted successfully.")
    except subprocess.CalledProcessError as error:
        stderr = (error.stderr or "").strip()
        if stderr:
            log.error("Failed to restart Xray service: %s", stderr)
        else:
            log.error("Failed to restart Xray service.")


def check_and_rotate(api: PanelAPI, config: Dict[str, Any]) -> List[Dict[str, Any]]:
    inbounds = api.get_inbounds()
    history = load_json_file(HISTORY_FILE, [])
    state = load_json_file(STATE_FILE, {})

    rotated_records: List[Dict[str, Any]] = []
    state_changed = False

    for inbound in inbounds:
        for client in extract_clients(inbound):
            if client["total"] <= 0:
                continue

            state_key = client_state_key(inbound, client)
            previous_rotation = state.get(state_key)

            if previous_rotation and should_reset_rotation_lock(previous_rotation, client):
                state.pop(state_key, None)
                previous_rotation = None
                state_changed = True
                log.info(
                    "Reset rotation lock for %s on %s.",
                    client["display_name"],
                    inbound.get("remark", inbound.get("id", "unknown")),
                )

            if not should_rotate_client(client, config):
                continue

            if previous_rotation:
                log.info(
                    "Skipping %s on %s because this quota cycle was already rotated.",
                    client["display_name"],
                    inbound.get("remark", inbound.get("id", "unknown")),
                )
                continue

            try:
                record = rotate_uuid(api, inbound, client, history)
                state[state_key] = {
                    "time": record["time"],
                    "email": client["email"],
                    "inbound_id": inbound.get("id"),
                    "total_bytes": client["total"],
                    "used_bytes": client["used"],
                    "old_uuid": record["old_uuid"],
                    "new_uuid": record["new_uuid"],
                }
                state_changed = True
                rotated_records.append(record)
            except Exception as error:  # pylint: disable=broad-except
                log.error(
                    "Failed to rotate UUID for %s: %s",
                    client["display_name"],
                    error,
                )

    if state_changed:
        save_json_file(STATE_FILE, state)

    return rotated_records


def main() -> None:
    urllib3.disable_warnings(urllib3.exceptions.InsecureRequestWarning)
    configure_logging()

    config = load_config()
    interval = int(config.get("check_interval", 300))

    log.info("%s v%s started.", APP_NAME, APP_VERSION)
    api = PanelAPI(config)

    while True:
        try:
            rotated_records = check_and_rotate(api, config)
            if rotated_records:
                restart_xray(config)
                log.info(
                    "Rotation cycle completed. %s client(s) updated.",
                    len(rotated_records),
                )
        except requests.exceptions.RequestException as error:
            log.warning("Panel connection failed: %s", error)
            try:
                api.login()
            except Exception as login_error:  # pylint: disable=broad-except
                log.error("Panel re-login failed: %s", login_error)
        except Exception:  # pylint: disable=broad-except
            log.exception("Unexpected error in the main loop.")

        time.sleep(interval)


if __name__ == "__main__":
    try:
        main()
    except KeyboardInterrupt:
        print("\nStopped by user.")
