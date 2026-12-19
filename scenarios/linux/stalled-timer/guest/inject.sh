#!/usr/bin/env bash
set -euo pipefail
systemctl disable --now inventory-refresh.timer
# Prove it is the scheduling path, rather than the refresh service, that failed.
systemctl start inventory-refresh.service
