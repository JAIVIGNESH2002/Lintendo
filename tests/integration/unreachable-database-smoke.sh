#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")/../.."

source tests/integration/interactive-common.sh
lintendo_interactive_smoke_init

printf 'Starting interactive smoke test for docker/unreachable-database.\n'
printf 'When the learner shell opens, restore payments-api database connectivity without replacing the app or deleting the database, then exit.\n'

./lintendo play docker/unreachable-database

