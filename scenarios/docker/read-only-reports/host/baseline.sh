#!/usr/bin/env bash
set -euo pipefail
instance="${1:?instance name required}"
incus exec "$instance" -- docker exec report-worker /usr/local/bin/report host-baseline
incus exec "$instance" -- grep -Fxq 'report:host-baseline' /var/lib/blackmesa/reports/host-baseline.txt
incus exec "$instance" -- rm -f /var/lib/blackmesa/reports/host-baseline.txt
