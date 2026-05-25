# Xray UUID Rotator v2

Rotate 3x-ui client UUIDs only when traffic is actually exhausted, prevent repeated rotations for the same quota cycle, and restart Xray automatically after a successful change.

[Persian README](README.fa.md)

## What Changed in v2

- Full project text is now in English.
- Rotation defaults to real depletion, not early cutoff.
- The same client is not rotated repeatedly for the same quota cycle.
- Renewal and quota reset are detected automatically.
- Xray is restarted after successful UUID updates.
- The installer supports direct GitHub raw installation.

## Requirements

- Linux server with `systemd`
- Python 3
- 3x-ui panel URL, username, and password
- Xray service managed by `systemctl` (default service name: `xray`)

## Install From GitHub

Use this one-liner:

```bash
bash <(curl -fsSL https://raw.githubusercontent.com/schmi7zz/xray_uuid_rotator/main/install.sh)
```

The installer downloads `uuid_rotator.py`, `uuid_rotator.service`, and `requirements.txt` directly from GitHub, asks for your panel credentials, writes the config, and starts the service.

If your default branch is not `main`, change the URL accordingly.

## Manual Install

1. Download or clone this repository.
2. Install the Python dependency:

```bash
python3 -m pip install -r requirements.txt
```

3. Create the required directories:

```bash
sudo mkdir -p /opt/uuid_rotator /etc/uuid_rotator /var/lib/uuid_rotator
```

4. Copy the script and service:

```bash
sudo cp uuid_rotator.py /opt/uuid_rotator/uuid_rotator.py
sudo chmod +x /opt/uuid_rotator/uuid_rotator.py
sudo cp uuid_rotator.service /etc/systemd/system/uuid_rotator.service
```

5. Create the config file:

```json
{
  "panel_url": "https://panel.example.com:2053",
  "username": "admin",
  "password": "your-password",
  "check_interval": 300,
  "threshold": 1.0,
  "verify_ssl": false,
  "rotate_on_depletion_only": true,
  "restart_xray": true,
  "xray_service": "xray",
  "request_timeout": 20
}
```

Save it as:

```bash
sudo nano /etc/uuid_rotator/config.json
```

6. Reload and start the service:

```bash
sudo systemctl daemon-reload
sudo systemctl enable uuid_rotator
sudo systemctl restart uuid_rotator
```

## How It Works

- The script logs in to the 3x-ui panel and reads all inbounds.
- Each client is checked against its current usage and quota.
- By default, rotation happens only when `used >= total`.
- A state file prevents repeated rotations for the same exhausted quota cycle.
- If the quota changes or usage resets after renewal, the lock is cleared automatically.
- After one or more successful UUID changes, the script restarts Xray.

## Files

- Script: `/opt/uuid_rotator/uuid_rotator.py`
- Config: `/etc/uuid_rotator/config.json`
- History: `/var/lib/uuid_rotator/history.json`
- State: `/var/lib/uuid_rotator/state.json`
- Log: `/var/log/uuid_rotator.log`
- Service: `uuid_rotator.service`

## Service Commands

```bash
sudo systemctl status uuid_rotator
sudo journalctl -u uuid_rotator -f
sudo systemctl restart uuid_rotator
sudo systemctl stop uuid_rotator
```

## Uninstall

Using the installer:

```bash
sudo bash install.sh uninstall
```

Or, if installed from GitHub:

```bash
bash <(curl -fsSL https://raw.githubusercontent.com/schmi7zz/xray_uuid_rotator/main/install.sh) uninstall
```

## Notes

- The GitHub installer works only after the repository and target branch are publicly reachable.
- If your Xray service has a different systemd unit name, change `xray_service` in the config.
- Full old and new UUID values are written to history and logs.

## License

This project is licensed under the MIT License. See [`LICENSE`](LICENSE).

## Telegram

- Channel: [@schmitzws](https://t.me/schmitzws)
- Contact: [@schmi7zz](https://t.me/schmi7zz)
