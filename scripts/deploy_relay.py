"""Deploy VibeHub Relay to remote Linux server via shared_ssh.py (reads .local-config.json)."""
import base64
import json
import os
import secrets
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
CLIENT = Path.home() / ".codex/skills/shared-lan-ssh/scripts/shared_ssh.py"
LOCAL_CFG = json.loads((ROOT / ".local-config.json").read_text("utf-8"))
PROFILE_115 = LOCAL_CFG["relayProfileId"]
SECRETS_FILE = ROOT / ".secrets.json"


def get_or_create_token() -> str:
    if SECRETS_FILE.exists():
        data = json.loads(SECRETS_FILE.read_text("utf-8"))
        if data.get("token"):
            return data["token"]
    token = secrets.token_urlsafe(32)
    SECRETS_FILE.write_text(json.dumps({"token": token}, indent=2), encoding="utf-8")
    return token


def ssh_exec(profile_id: str, cmd: str, timeout: int = 30) -> str:
    proc = subprocess.run(
        [sys.executable, str(CLIENT), "exec", "--profile-id", profile_id, "--command", cmd, "--timeout", str(timeout)],
        capture_output=True,
        encoding="utf-8",
        errors="replace",
        env={**os.environ, "PYTHONIOENCODING": "utf-8"},
    )
    if proc.returncode != 0 and not proc.stdout.strip():
        raise RuntimeError(f"SSH helper failed: {proc.stderr[:1000]}")
    res = json.loads(proc.stdout)
    if res.get("timedOut") or res.get("exitCode") != 0:
        raise RuntimeError(f"Remote error (exit {res.get('exitCode')}): {(res.get('stderr') or res.get('stdout'))[-2000:]}")
    return res.get("stdout", "")


def upload_bytes(profile_id: str, data: bytes, remote_path: str) -> None:
    b64 = base64.b64encode(data).decode("ascii")
    chunk_size = 6000
    for i in range(0, len(b64), chunk_size):
        chunk = b64[i : i + chunk_size]
        redir = ">" if i == 0 else ">>"
        ssh_exec(profile_id, f"printf '%s' '{chunk}' | base64 -d {redir} {remote_path}")


def deploy():
    token = get_or_create_token()
    relay_src = (ROOT / "relay" / "relay_server.py").read_bytes()

    print("[1/4] Creating /opt/vibe-hub-relay on 1.15 (preserving meta.json)...")
    ssh_exec(
        PROFILE_115,
        "mkdir -p /opt/vibe-hub-relay && chmod 700 /opt/vibe-hub-relay && "
        "if [ -f /opt/codex-mobile-relay/meta.json ] && [ ! -f /opt/vibe-hub-relay/meta.json ]; then "
        "cp -p /opt/codex-mobile-relay/meta.json /opt/vibe-hub-relay/meta.json; fi",
    )

    print(f"[2/4] Uploading relay_server.py ({len(relay_src)} bytes)...")
    upload_bytes(PROFILE_115, relay_src, "/opt/vibe-hub-relay/relay_server.py")
    ssh_exec(PROFILE_115, "chmod 755 /opt/vibe-hub-relay/relay_server.py")

    env_content = f"RELAY_HOST=127.0.0.1\nRELAY_PORT=17881\nACCESS_TOKEN={token}\nBRIDGE_TOKEN={token}\nMETA_PATH=/opt/vibe-hub-relay/meta.json\n"
    upload_bytes(PROFILE_115, env_content.encode("utf-8"), "/opt/vibe-hub-relay/.env")
    ssh_exec(PROFILE_115, "chmod 600 /opt/vibe-hub-relay/.env")

    unit = """[Unit]
Description=VibeHub WebSocket Relay
After=network.target

[Service]
Type=simple
WorkingDirectory=/opt/vibe-hub-relay
EnvironmentFile=/opt/vibe-hub-relay/.env
ExecStart=/usr/bin/python3 -u /opt/vibe-hub-relay/relay_server.py
TimeoutStopSec=3
Restart=always
RestartSec=2
LimitNOFILE=65536

[Install]
WantedBy=multi-user.target
"""
    print("[3/4] Installing systemd service vibe-hub-relay (migrating from codex-mobile-relay)...")
    upload_bytes(PROFILE_115, unit.encode("utf-8"), "/etc/systemd/system/vibe-hub-relay.service")
    ssh_exec(
        PROFILE_115,
        "systemctl disable --now codex-mobile-relay 2>/dev/null || true; "
        "rm -f /etc/systemd/system/codex-mobile-relay.service; "
        "systemctl daemon-reload && systemctl enable vibe-hub-relay && systemctl restart vibe-hub-relay && sleep 1 && systemctl is-active vibe-hub-relay",
    )

    print("[4/4] Configuring Nginx /codex-relay/ proxy on 1.15...")
    nginx_patch = r"""python3 - <<'PY'
from pathlib import Path
conf = Path("/etc/nginx/conf.d/capable-https.conf")
text = conf.read_text("utf-8")
marker = "location ^~ /codex-relay/"
if marker not in text:
    backup = Path("/etc/nginx/conf.d/capable-https.conf.bak.codex-mobile")
    if not backup.exists():
        backup.write_text(text, encoding="utf-8")
    block = '''    location ^~ /codex-relay/ {
        proxy_pass http://127.0.0.1:17881/;
        proxy_read_timeout 3600s;
        proxy_send_timeout 3600s;
        proxy_buffering off;
    }
    location / { return 404; }'''
    target = "    location / { return 404; }"
    assert target in text, "Expected location / block not found"
    conf.write_text(text.replace(target, block, 1), encoding="utf-8")
    print("Nginx config updated")
else:
    print("Nginx config already contains /codex-relay/")
PY
nginx -t && systemctl reload nginx
curl -sk https://127.0.0.1/codex-relay/health
"""
    out = ssh_exec(PROFILE_115, nginx_patch, timeout=20)
    print("Relay health check output:", out.strip())


if __name__ == "__main__":
    deploy()
