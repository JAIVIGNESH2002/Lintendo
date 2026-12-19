#!/usr/bin/env bash
set -euo pipefail
systemctl is-enabled --quiet inventory-refresh.timer
systemctl is-active --quiet inventory-refresh.timer
for _ in {1..16}; do
  if [ -s /var/lib/inventory-refresh/count ] && [ "$(cat /var/lib/inventory-refresh/count)" -ge 2 ]; then exit 0; fi
  sleep 1
done
echo "refresh timer did not execute twice" >&2
exit 1
