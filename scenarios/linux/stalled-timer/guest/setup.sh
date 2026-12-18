#!/usr/bin/env bash
set -euo pipefail
install -m 0644 /opt/blackmesa/inventory-refresh.service /etc/systemd/system/inventory-refresh.service
install -m 0644 /opt/blackmesa/inventory-refresh.timer /etc/systemd/system/inventory-refresh.timer
systemctl daemon-reload
systemctl enable --now inventory-refresh.timer
