#!/usr/bin/env bash
set -euo pipefail
systemctl is-active --quiet inventory.service
systemctl is-active --quiet nginx.service
for _ in {1..20}; do
  if python3 -c 'from urllib.request import urlopen; assert urlopen("http://127.0.0.1/health", timeout=2).read().strip() == b"inventory-ready"' 2>/dev/null; then
    exit 0
  fi
  sleep 0.5
done
echo "inventory gateway did not become ready" >&2
exit 1
