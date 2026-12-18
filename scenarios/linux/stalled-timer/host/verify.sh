#!/usr/bin/env bash
set -euo pipefail
instance="${1:?instance name required}"
incus exec "$instance" -- systemctl is-active --quiet inventory-refresh.timer
incus exec "$instance" -- systemctl is-enabled --quiet inventory-refresh.timer
before="$(incus exec "$instance" -- cat /var/lib/inventory-refresh/count)"
[[ "$before" =~ ^[0-9]+$ ]]
for _ in {1..16}; do
  after="$(incus exec "$instance" -- cat /var/lib/inventory-refresh/count)"
  if [[ "$after" =~ ^[0-9]+$ ]] && [ "$after" -ge "$((before + 2))" ]; then
    printf '✓ Timer is active and enabled\n✓ Two fresh refreshes completed\n'
    exit 0
  fi
  sleep 1
done
echo "expected at least two fresh periodic refreshes" >&2
exit 1
