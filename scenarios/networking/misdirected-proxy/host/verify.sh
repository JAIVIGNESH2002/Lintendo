#!/usr/bin/env bash
set -euo pipefail
instance="${1:?instance name required}"
ip="${2:?instance IP required}"
incus exec "$instance" -- systemctl is-active --quiet inventory.service
incus exec "$instance" -- systemctl is-active --quiet nginx.service
incus exec "$instance" -- nginx -t
incus exec "$instance" -- python3 -c 'from urllib.request import urlopen; assert urlopen("http://127.0.0.1:8081/health", timeout=2).read().strip() == b"inventory-ready"'
wget -q -t 1 -T 5 -O - "http://$ip/health" | grep -Fx inventory-ready >/dev/null
# Check that the original service still listens solely on loopback.
listeners="$(incus exec "$instance" -- ss -H -ltn 'sport = :8081')"
[ "$(awk '{print $4}' <<< "$listeners")" = '127.0.0.1:8081' ]
# Direct guest-IP reachability must not bypass the gateway.
if wget -q -t 1 -T 2 -O /dev/null "http://$ip:8081/health"; then exit 1; fi
printf '✓ Inventory application and nginx are active\n✓ Gateway returns the expected response\n✓ Backend remains loopback-only\n'
