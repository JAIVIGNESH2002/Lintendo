#!/usr/bin/env bash
set -euo pipefail
docker rm -f report-worker >/dev/null
docker run -d --name report-worker --mount type=bind,src=/var/lib/blackmesa/reports,dst=/reports,readonly inventory-report-worker:local
