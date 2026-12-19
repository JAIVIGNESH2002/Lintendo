#!/usr/bin/env bash
set -euo pipefail
install -m 0644 /opt/blackmesa/inventory.service /etc/systemd/system/inventory.service
install -m 0644 /opt/blackmesa/inventory.conf /etc/nginx/sites-available/inventory
rm -f /etc/nginx/sites-enabled/default
ln -sfn /etc/nginx/sites-available/inventory /etc/nginx/sites-enabled/inventory
systemctl daemon-reload
systemctl enable --now inventory.service
nginx -t
systemctl enable nginx.service
systemctl restart nginx.service
