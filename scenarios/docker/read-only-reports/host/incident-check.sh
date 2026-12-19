#!/usr/bin/env bash
set -euo pipefail
instance="${1:?instance name required}"
incus exec "$instance" -- docker exec report-worker cat /reports/archive.txt | grep -Fxq 'archived-report:2026'
mount="$(incus exec "$instance" -- docker inspect -f '{{range .Mounts}}{{if eq .Destination "/reports"}}{{.Source}}:{{.RW}}{{end}}{{end}}' report-worker)"
[ "$mount" = /var/lib/blackmesa/reports:false ]
if incus exec "$instance" -- docker exec report-worker /usr/local/bin/report incident-probe; then
  echo "Report generation unexpectedly worked" >&2
  exit 1
fi
