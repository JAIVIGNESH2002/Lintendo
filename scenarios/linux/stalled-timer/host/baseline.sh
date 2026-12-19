#!/usr/bin/env bash
set -euo pipefail
instance="${1:?instance name required}"
incus exec "$instance" -- systemctl is-active --quiet inventory-refresh.timer
incus exec "$instance" -- systemctl is-enabled --quiet inventory-refresh.timer
