#!/usr/bin/env bash
set -euo pipefail
instance="${1:?instance name required}"
ip="${2:?instance IP required}"
incus exec "$instance" -- systemctl is-active --quiet inventory.service
incus exec "$instance" -- systemctl is-active --quiet orders.service
incus exec "$instance" -- python3 -c 'from urllib.request import urlopen; assert urlopen("http://127.0.0.1:8091/health", timeout=2).read().strip() == b"inventory-ok"'
response="$(wget -S -t 1 -T 5 -O /dev/null "http://$ip:8080/health" 2>&1 || true)"
grep -Eq 'HTTP/[0-9.]+ 503' <<< "$response"
