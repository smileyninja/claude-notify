#!/usr/bin/env bash
# Configure Claude Code hooks on this machine to POST to the claude-notify daemon.
# Run this on every machine where you use Claude Code.
#
# Usage: ./install_hooks.sh <daemon-host> [port]
#   daemon-host  IP or hostname of the machine running notify_daemon.py
#                Use 'localhost' if running on the display machine itself.
#                Use your Tailscale hostname/IP for remote machines.
#   port         Optional. Default: 9876
set -euo pipefail

HOST="${1:-}"
PORT="${2:-9876}"
TOKEN="${3:-}"

if [[ -z "$HOST" ]]; then
    echo "Usage: $0 <daemon-host> [port] [token]" >&2
    echo "  Example: $0 localhost" >&2
    echo "  Example: $0 fedora.tailcXXXX.ts.net 9876 \$(cat ~/.config/claude-notify/token)" >&2
    echo "  Example: $0 100.64.0.5 9876 mytoken" >&2
    exit 1
fi

BASE_URL="http://${HOST}:${PORT}"
SETTINGS="$HOME/.claude/settings.json"

# Verify daemon is reachable
if command -v curl &>/dev/null; then
    if ! curl -sf --max-time 3 "${BASE_URL}/ping" &>/dev/null; then
        echo "WARNING: daemon not reachable at ${BASE_URL}/ping" >&2
        echo "  Make sure notify_daemon.py is running on $HOST" >&2
        echo "  Continuing anyway — hooks will silently fail until daemon is up." >&2
    else
        echo "Daemon reachable at $BASE_URL"
    fi
fi

mkdir -p "$HOME/.claude"

# Read existing settings or start fresh
if [[ -f "$SETTINGS" ]]; then
    existing=$(cat "$SETTINGS")
else
    existing="{}"
fi

# Build the hook command (curl, silent, non-blocking, reads stdin)
AUTH_HEADER=""
if [[ -n "$TOKEN" ]]; then
    AUTH_HEADER=" -H 'Authorization: Bearer ${TOKEN}'"
fi
CURL_CMD_NOTIFY="curl -sf --max-time 3 -X POST ${BASE_URL}/notify -H 'Content-Type: application/json'${AUTH_HEADER} -d @- || true"
CURL_CMD_STOP="curl -sf --max-time 3 -X POST ${BASE_URL}/stop -H 'Content-Type: application/json'${AUTH_HEADER} -d @- || true"

# Merge hooks into existing settings using python3
python3 - "$SETTINGS" "$CURL_CMD_NOTIFY" "$CURL_CMD_STOP" "$existing" <<'PYEOF'
import json, sys

settings_path = sys.argv[1]
cmd_notify    = sys.argv[2]
cmd_stop      = sys.argv[3]
existing_raw  = sys.argv[4]

try:
    settings = json.loads(existing_raw)
except json.JSONDecodeError:
    settings = {}

if "hooks" not in settings:
    settings["hooks"] = {}

settings["hooks"]["Notification"] = [
    {"hooks": [{"type": "command", "command": cmd_notify}]}
]
settings["hooks"]["Stop"] = [
    {"hooks": [{"type": "command", "command": cmd_stop}]}
]

with open(settings_path, "w") as f:
    json.dump(settings, f, indent=2)
    f.write("\n")

print(f"Wrote hooks to {settings_path}")
PYEOF

echo ""
echo "Hooks configured:"
echo "  Notification -> POST ${BASE_URL}/notify"
echo "  Stop         -> POST ${BASE_URL}/stop"
echo ""
echo "Test with:"
echo "  echo '{\"message\":\"test\"}' | curl -s -X POST ${BASE_URL}/notify -H 'Content-Type: application/json' -d @-"
