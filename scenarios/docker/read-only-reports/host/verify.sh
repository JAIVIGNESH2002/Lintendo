#!/usr/bin/env bash
set -euo pipefail
instance="${1:?instance name required}"
image="$(incus exec "$instance" -- docker inspect -f '{{.Image}}' report-worker)"
original="$(incus exec "$instance" -- docker image inspect -f '{{.Id}}' inventory-report-worker:local)"
[ "$image" = "$original" ]
mount="$(incus exec "$instance" -- docker inspect -f '{{range .Mounts}}{{if eq .Destination "/reports"}}{{.Source}}:{{.RW}}{{end}}{{end}}' report-worker)"
[ "$mount" = /var/lib/blackmesa/reports:true ]
incus exec "$instance" -- grep -Fxq 'archived-report:2026' /var/lib/blackmesa/reports/archive.txt
token="verify-$(date +%s%N)-$$"
cleanup() { incus exec "$instance" -- rm -f "/var/lib/blackmesa/reports/$token.txt" >/dev/null 2>&1 || true; }
trap cleanup EXIT
incus exec "$instance" -- docker exec report-worker /usr/local/bin/report "$token"
incus exec "$instance" -- grep -Fxq "report:$token" "/var/lib/blackmesa/reports/$token.txt"
printf '✓ Original worker image retained\n✓ Existing archive preserved\n✓ Fresh report written to persistent storage\n'
