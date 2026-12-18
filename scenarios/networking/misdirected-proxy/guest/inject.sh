#!/usr/bin/env bash
set -euo pipefail
sed -i 's|proxy_pass http://127.0.0.1:8081;|proxy_pass http://127.0.0.1:8082;|' /etc/nginx/sites-available/inventory
grep -Fq 'proxy_pass http://127.0.0.1:8082;' /etc/nginx/sites-available/inventory
nginx -t
systemctl reload nginx.service
