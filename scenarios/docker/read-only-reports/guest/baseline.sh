#!/usr/bin/env bash
set -euo pipefail
docker exec report-worker /usr/local/bin/report baseline
grep -Fxq 'report:baseline' /var/lib/blackmesa/reports/baseline.txt
rm -f /var/lib/blackmesa/reports/baseline.txt
