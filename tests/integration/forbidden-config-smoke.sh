#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")/../.."

source tests/integration/interactive-common.sh
lintendo_interactive_smoke_init

printf 'Starting interactive smoke test for linux/forbidden-config.\n'
printf 'When the learner shell opens, restore blackmesa read access to /etc/blackmesa/telemetry.conf, restart telemetry.service, then exit.\n'

./lintendo play linux/forbidden-config

