#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")/../.."

source tests/integration/interactive-common.sh
lintendo_interactive_smoke_init

printf 'Starting interactive smoke test for linux/restless-worker.\n'
printf 'When the learner shell opens, restore worker runtime configuration, restart restless-worker.service, then exit.\n'

./lintendo play linux/restless-worker

