#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")/../.."

source tests/integration/interactive-common.sh
lintendo_interactive_smoke_init

printf 'Starting interactive smoke test for linux/silent-service.\n'
printf 'When the learner shell opens, fix /opt/blackmesa/status-server.py, restart blackmesa.service, then exit.\n'

./lintendo play linux/silent-service
