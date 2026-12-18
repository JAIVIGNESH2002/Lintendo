#!/usr/bin/env bash
set -euo pipefail
instance="${1:?instance name required}"
ip="${2:?instance IP required}"
incus exec "$instance" -- systemctl is-active --quiet inventory.service
incus exec "$instance" -- systemctl is-active --quiet nginx.service
incus exec "$instance" -- python3 -c 'from urllib.request import urlopen; assert urlopen("http://127.0.0.1:8081/health", timeout=2).read().strip() == b"inventory-ready"'
# Reload is graceful, so poll briefly for the gateway's specific HTTP error.
for _ in {1..10}; do
  response="$(wget -S -t 1 -T 3 -O /dev/null "http://$ip/health" 2>&1 || true)"
  if grep -Eq 'HTTP/[0-9.]+ 502' <<< "$response"; then exit 0; fi
  sleep 0.5
done
echo "expected nginx HTTP 502 after incident injection" >&2
exit 1
