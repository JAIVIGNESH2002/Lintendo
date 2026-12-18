#!/usr/bin/env bash
set -euo pipefail
ip="${2:?instance IP required}"
wget -q -t 1 -T 5 -O - "http://$ip/health" | grep -Fx inventory-ready >/dev/null
