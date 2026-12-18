#!/usr/bin/env bash
set -euo pipefail
for _ in {1..20}; do
  if python3 -c 'from urllib.request import urlopen; assert urlopen("http://127.0.0.1:8080/health", timeout=3).read().strip() == b"orders-ready"' 2>/dev/null; then exit 0; fi
  sleep 0.5
done
echo "order API did not become ready" >&2
exit 1
