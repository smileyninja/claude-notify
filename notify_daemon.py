#!/usr/bin/env python3
"""
Claude Code notification daemon.
Receives POST requests from Claude Code hooks and shows desktop notifications + plays sound.
Run on the machine with a display; remote machines POST to it via Tailscale.
"""

import json
import os
import subprocess
import sys
from http.server import BaseHTTPRequestHandler, HTTPServer

PORT = int(os.environ.get("NOTIFY_PORT", "9876"))

# Allow localhost and any Tailscale CGNAT address (100.64.0.0/10)
_TS_BASE = (100 << 24) | (64 << 16)
_TS_MASK = 0xFFC00000

def _allowed(ip: str) -> bool:
    if ip in ("127.0.0.1", "::1"):
        return True
    try:
        parts = [int(x) for x in ip.split(".")]
        if len(parts) != 4:
            return False
        packed = (parts[0] << 24) | (parts[1] << 16) | (parts[2] << 8) | parts[3]
        return (packed & _TS_MASK) == _TS_BASE
    except ValueError:
        return False

SOUND_NOTIFY = "/usr/share/sounds/freedesktop/stereo/message.oga"
SOUND_STOP = "/usr/share/sounds/freedesktop/stereo/complete.oga"
SOUND_FALLBACK = "/usr/share/sounds/freedesktop/stereo/bell.oga"


def play_sound(path: str) -> None:
    if os.path.exists(path):
        subprocess.Popen(["paplay", path], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    elif os.path.exists(SOUND_FALLBACK):
        subprocess.Popen(["paplay", SOUND_FALLBACK], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)


def send_notification(summary: str, body: str = "", urgency: str = "normal") -> None:
    args = ["notify-send", "--app-name=Claude Code", f"--urgency={urgency}"]
    icon = "/usr/share/icons/hicolor/scalable/apps/claude-ai.svg"
    if os.path.exists(icon):
        args += [f"--icon={icon}"]
    args += [summary]
    if body:
        args.append(body)
    subprocess.Popen(args, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)


def read_body(handler: BaseHTTPRequestHandler) -> dict:
    length = int(handler.headers.get("Content-Length", 0))
    raw = handler.rfile.read(length) if length > 0 else b"{}"
    try:
        return json.loads(raw)
    except json.JSONDecodeError:
        return {}


class HookHandler(BaseHTTPRequestHandler):
    def log_message(self, fmt, *args):
        print(f"[claude-notify] {self.address_string()} - {fmt % args}", file=sys.stderr)

    def send_ok(self):
        self.send_response(200)
        self.send_header("Content-Type", "application/json")
        self.end_headers()
        self.wfile.write(b'{"ok":true}')

    def do_POST(self):
        if not _allowed(self.client_address[0]):
            self.send_response(403)
            self.end_headers()
            return

        data = read_body(self)

        if self.path == "/notify":
            # Notification hook: Claude needs user attention
            message = data.get("message", "Claude needs your attention")
            title = data.get("title", "Claude Code")
            send_notification(title, message, urgency="normal")
            play_sound(SOUND_NOTIFY)

        elif self.path == "/stop":
            # Stop hook: Claude finished a task
            message = data.get("message", "Task complete")
            title = data.get("title", "Claude Code — Done")
            send_notification(title, message, urgency="low")
            play_sound(SOUND_STOP)

        elif self.path == "/ping":
            pass  # health check

        else:
            self.send_response(404)
            self.end_headers()
            return

        self.send_ok()

    def do_GET(self):
        if self.path == "/ping":
            self.send_ok()
        else:
            self.send_response(404)
            self.end_headers()


def main():
    server = HTTPServer(("0.0.0.0", PORT), HookHandler)
    print(f"[claude-notify] listening on 0.0.0.0:{PORT}", file=sys.stderr)
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        print("[claude-notify] shutting down", file=sys.stderr)


if __name__ == "__main__":
    main()
