#!/usr/bin/env bash
set -euo pipefail
instance="${1:?instance name required}"
ip="${2:?instance IP required}"
incus exec "$instance" -- systemctl is-active --quiet inventory.service
incus exec "$instance" -- systemctl is-active --quiet orders.service
incus exec "$instance" -- grep -Fq 'http://inventory.lintendo.test:8091/health' /opt/blackmesa/orders.py
resolved="$(incus exec "$instance" -- getent ahostsv4 inventory.lintendo.test)"
[ "$(awk '{print $1}' <<< "$resolved" | sort -u)" = 127.0.0.1 ]
incus exec "$instance" -- python3 -c 'from urllib.request import urlopen; assert urlopen("http://inventory.lintendo.test:8091/health", timeout=2).read().strip() == b"inventory-ok"'
wget -q -t 1 -T 5 -O - "http://$ip:8080/health" | grep -Fx orders-ready >/dev/null
printf '✓ Internal name resolves to the inventory service\n✓ Inventory is reachable by name\n✓ Orders API returns healthy response\n'
