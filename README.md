# claude-notify

Linux/Fedora desktop notifications and sound alerts when [Claude Code](https://claude.ai/code) needs your attention — a Linux equivalent of [claudecodenotify](https://github.com/narlei/claudecodenotify) for macOS.

When Claude Code finishes a task or needs input, you get a GNOME notification banner and a sound, even if you're SSH'd into a remote machine.

## How it works

A small Python HTTP daemon runs on your local display machine. Claude Code hooks on any machine POST to it when events fire. Works over [Tailscale](https://tailscale.com/) so remote machines can reach your desktop.

```
node804 (SSH) ──── Tailscale ──→ fedora-desktop:9876 ──→ notify-send + paplay
```

## Requirements

- Python 3 (stdlib only, no pip dependencies)
- `notify-send` — GNOME desktop notifications
- `paplay` — sound playback (PipeWire/PulseAudio)
- `curl` — on any machine running Claude Code hooks
- systemd user session

```bash
# Fedora/RHEL
sudo dnf install libnotify pipewire-utils
```

## Installation

### 1. Display machine (where you want notifications)

Clone the repo and run the installer:

```bash
git clone https://github.com/smileyninja/claude-notify.git ~/projects/claude-notify
cd ~/projects/claude-notify
./install.sh
```

This installs and starts a systemd user service (`claude-notify.service`) that listens on port 9876.

### 2. Configure Claude Code hooks

**On the same machine as the daemon:**

```bash
./install_hooks.sh localhost
```

**On a remote machine (SSH'd in via Tailscale):**

```bash
./install_hooks.sh your-desktop.tailXXXX.ts.net
# or by IP:
./install_hooks.sh 100.64.0.5
```

This writes `Notification` and `Stop` hooks into `~/.claude/settings.json`.

## Testing

```bash
# Should trigger a notification + sound
echo '{"message":"Claude needs your attention"}' | \
  curl -s -X POST http://localhost:9876/notify \
  -H 'Content-Type: application/json' -d @-

# Health check
curl http://localhost:9876/ping
```

## Managing the service

```bash
systemctl --user status claude-notify
systemctl --user restart claude-notify
systemctl --user stop claude-notify
journalctl --user -u claude-notify -f   # live logs
```

## Customizing the port

Set `NOTIFY_PORT` before starting the daemon, or edit the service file:

```bash
NOTIFY_PORT=9999 python3 notify_daemon.py
```

## Hook events

| Endpoint | Claude Code hook | Triggered when |
|----------|-----------------|----------------|
| `POST /notify` | `Notification` | Claude needs user input or attention |
| `POST /stop` | `Stop` | Claude finishes a task |
| `GET /ping` | — | Health check |
