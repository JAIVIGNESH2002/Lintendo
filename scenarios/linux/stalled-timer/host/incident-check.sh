#!/usr/bin/env bash
set -euo pipefail
instance="${1:?instance name required}"
[ "$(incus exec "$instance" -- systemctl is-active inventory-refresh.timer || true)" = inactive ]
[ "$(incus exec "$instance" -- systemctl is-enabled inventory-refresh.timer || true)" = disabled ]
before="$(incus exec "$instance" -- cat /var/lib/inventory-refresh/count)"
[[ "$before" =~ ^[0-9]+$ ]]
sleep 5
[ "$(incus exec "$instance" -- cat /var/lib/inventory-refresh/count)" = "$before" ]
