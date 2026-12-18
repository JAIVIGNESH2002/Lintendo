#!/usr/bin/env bash
set -euo pipefail
printf '127.0.0.1 inventory.lintendo.test\n' >> /etc/hosts
for service in inventory orders; do
  install -m 0644 "/opt/blackmesa/$service.service" "/etc/systemd/system/$service.service"
done
systemctl daemon-reload
systemctl enable --now inventory.service orders.service
