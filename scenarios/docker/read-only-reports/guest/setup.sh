#!/usr/bin/env bash
set -euo pipefail
systemctl enable --now docker.service
for _ in {1..30}; do
  if docker info >/dev/null 2>&1; then break; fi
  sleep 1
done
install -d -m 0755 /var/lib/blackmesa/reports
printf 'archived-report:2026\n' > /var/lib/blackmesa/reports/archive.txt
docker build -t inventory-report-worker:local -f /opt/blackmesa/report-worker.Dockerfile /opt/blackmesa
# Record the image ID at setup, not the mutable tag used by the learner.
install -d -m 0700 /var/lib/blackmesa/quest-evidence
docker image inspect -f '{{.Id}}' inventory-report-worker:local > /var/lib/blackmesa/quest-evidence/report-image
docker run -d --name report-worker --mount type=bind,src=/var/lib/blackmesa/reports,dst=/reports inventory-report-worker:local
