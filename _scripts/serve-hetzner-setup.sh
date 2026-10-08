#!/usr/bin/env bash
# Share the Hetzner setup walkthrough with devices on your tailnet (for example,
# a phone running Termius) until Ctrl-C. Tailnet-only: this uses `tailscale serve`,
# never Funnel. The Standalone and App Store Tailscale apps cannot serve files
# directly, so a loopback-only Python server holds a copy of the two pages.
set -euo pipefail

port="${PORT:-8765}"
https_port="${HTTPS_PORT:-8443}"
root="$(cd "$(dirname "$0")/.." && pwd)"
dir="$(mktemp -d)"

cp "$root/_docs/hetzner-vps-setup.html" "$dir/index.html"
cp "$root/_docs/hetzner-vps.html" "$dir/hetzner-vps.html"

python3 -m http.server "$port" --bind 127.0.0.1 --directory "$dir" >/dev/null 2>&1 &
server=$!

cleanup() {
  tailscale serve --https="$https_port" off >/dev/null 2>&1 || true
  kill "$server" 2>/dev/null || true
  rm -rf "$dir"
}
trap cleanup EXIT INT TERM

# A dedicated HTTPS port leaves any existing serve config on 443 untouched.
tailscale serve --bg --https="$https_port" "http://127.0.0.1:$port"
name="$(tailscale status --json | python3 -c 'import json, sys; print(json.load(sys.stdin)["Self"]["DNSName"].rstrip("."))')"

echo "Open on your phone: https://$name:$https_port/"
echo "Sharing a snapshot of the page; re-run after editing it. Ctrl-C stops sharing."
wait "$server"
