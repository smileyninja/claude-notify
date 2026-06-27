#!/usr/bin/env bash
# Install claude-notify daemon as a systemd user service on the display machine.
# Run this on the machine where you want notifications to appear.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SERVICE_DIR="$HOME/.config/systemd/user"
SERVICE_NAME="claude-notify.service"

# Check dependencies
for cmd in python3 notify-send paplay; do
    if ! command -v "$cmd" &>/dev/null; then
        echo "ERROR: '$cmd' not found. Install it first." >&2
        case "$cmd" in
            notify-send) echo "  Fedora/RHEL: sudo dnf install libnotify" ;;
            paplay)       echo "  Fedora/RHEL: sudo dnf install pipewire-utils   # or pulseaudio-utils" ;;
        esac
        exit 1
    fi
done

TOKEN_DIR="$HOME/.config/claude-notify"
TOKEN_FILE="$TOKEN_DIR/token"
mkdir -p "$TOKEN_DIR"
if [[ ! -f "$TOKEN_FILE" ]]; then
    python3 -c "import secrets; print(secrets.token_hex(32))" > "$TOKEN_FILE"
    chmod 600 "$TOKEN_FILE"
fi
TOKEN="$(cat "$TOKEN_FILE")"

mkdir -p "$SERVICE_DIR"
cp "$SCRIPT_DIR/$SERVICE_NAME" "$SERVICE_DIR/$SERVICE_NAME"

# Point ExecStart at the actual script location and inject token
sed -i "s|%h/projects/claude-notify|$SCRIPT_DIR|g" "$SERVICE_DIR/$SERVICE_NAME"
sed -i "s|Environment=NOTIFY_TOKEN=|Environment=NOTIFY_TOKEN=$TOKEN|" "$SERVICE_DIR/$SERVICE_NAME"

systemctl --user daemon-reload
systemctl --user enable --now "$SERVICE_NAME"

echo "claude-notify installed and started."
echo "Status: $(systemctl --user is-active $SERVICE_NAME)"
echo ""
echo "Token saved to: $TOKEN_FILE"
echo ""
echo "To configure hooks on this machine, run:"
echo "  ./install_hooks.sh localhost"
echo ""
echo "To configure hooks on a remote machine pointing here, copy the token"
echo "  and run on that machine:"
echo "  ./install_hooks.sh <your-tailscale-hostname-or-ip> 9876 \$(cat $TOKEN_FILE)"
