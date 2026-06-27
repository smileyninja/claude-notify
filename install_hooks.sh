#!/usr/bin/env bash
# Configure Claude Code hooks to POST to the claude-notify daemon.
# Run this on every machine where you use Claude Code.
#
# Usage:
#   ./install_hooks.sh localhost              # display machine (daemon on same host)
#   ./install_hooks.sh <host-or-ip> [port]   # fixed remote daemon
#   ./install_hooks.sh --dynamic [port]      # headless machine: target whoever SSH'd in
set -euo pipefail

PORT="${2:-9876}"
SETTINGS="$HOME/.claude/settings.json"

if [[ "${1:-}" == "--dynamic" ]]; then
    # Headless machine: read the connecting machine's IP from $SSH_CLIENT at hook fire time
    BASE_URL='http://$(echo $SSH_CLIENT | cut -d" " -f1)'":{$PORT}"
    CURL_CMD_NOTIFY="HOST=\$(echo \$SSH_CLIENT | cut -d' ' -f1); curl -sf --max-time 3 -X POST http://\${HOST}:${PORT}/notify -H 'Content-Type: application/json' -d @- || true"
    CURL_CMD_STOP="HOST=\$(echo \$SSH_CLIENT | cut -d' ' -f1); curl -sf --max-time 3 -X POST http://\${HOST}:${PORT}/stop -H 'Content-Type: application/json' -d @- || true"
    echo "Configuring dynamic hooks (target = \$SSH_CLIENT at runtime)"
else
    HOST="${1:-}"
    if [[ -z "$HOST" ]]; then
        echo "Usage: $0 <daemon-host> [port]" >&2
        echo "       $0 --dynamic [port]" >&2
        exit 1
    fi

    BASE_URL="http://${HOST}:${PORT}"

    if command -v curl &>/dev/null; then
        if ! curl -sf --max-time 3 "${BASE_URL}/ping" &>/dev/null; then
            echo "WARNING: daemon not reachable at ${BASE_URL}/ping" >&2
            echo "  Continuing anyway — hooks will silently fail until daemon is up." >&2
        else
            echo "Daemon reachable at $BASE_URL"
        fi
    fi

    CURL_CMD_NOTIFY="curl -sf --max-time 3 -X POST ${BASE_URL}/notify -H 'Content-Type: application/json' -d @- || true"
    CURL_CMD_STOP="curl -sf --max-time 3 -X POST ${BASE_URL}/stop -H 'Content-Type: application/json' -d @- || true"
fi

mkdir -p "$HOME/.claude"
if [[ -f "$SETTINGS" ]]; then
    existing=$(cat "$SETTINGS")
else
    existing="{}"
fi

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
echo "Hooks configured."
echo ""
echo "Test with:"
echo "  echo '{\"message\":\"test\"}' | curl -s -X POST http://localhost:${PORT}/notify -H 'Content-Type: application/json' -d @-"
