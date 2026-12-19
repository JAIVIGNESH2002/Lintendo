#!/usr/bin/env bash
# Explicit opt-in: creates real disposable Incus environments and pulls images.
set -euo pipefail
cd "$(dirname "$0")/../.."
if [ "${LINTENDO_RUN_INCUS_TESTS:-0}" != 1 ]; then
  echo 'Set LINTENDO_RUN_INCUS_TESTS=1 on an isolated Incus lab host.' >&2
  exit 2
fi
quests=(
  linux/silent-service linux/forbidden-config linux/restless-worker
  docker/unreachable-database docker/read-only-reports
  linux/stalled-timer networking/misdirected-proxy networking/unresolved-service
)
if [ "$#" -gt 0 ]; then
  for requested in "$@"; do
    matched=0
    for known in "${quests[@]}"; do
      if [ "$requested" = "$known" ]; then matched=1; break; fi
    done
    if [ "$matched" = 0 ]; then
      printf 'No known smoke-test repair for %s\n' "$requested" >&2
      exit 2
    fi
  done
  quests=("$@")
fi
command -v incus >/dev/null
command -v wget >/dev/null
incus list --format csv >/dev/null
# Always isolate test state from the learner's active quest.
LINTENDO_STATE_DIR="$(mktemp -d)"
export LINTENDO_STATE_DIR
cleanup() {
  local original_status=$?
  if [ -f "$LINTENDO_STATE_DIR/state" ]; then
    if [ "$original_status" -ne 0 ] && [ "${LINTENDO_SMOKE_DIAGNOSTICS:-0}" = 1 ]; then
      local failed_instance
      failed_instance="$(sed -n 's/^instance_name=//p' "$LINTENDO_STATE_DIR/state")"
      if [[ "$failed_instance" =~ ^lintendo-[a-z0-9-]+$ ]]; then
        printf '\nDiagnostic for %s (before cleanup):\n' "$failed_instance" >&2
        incus info "$failed_instance" --show-log >&2 || true
        incus exec "$failed_instance" -- journalctl -b -n 100 --no-pager >&2 || true
      fi
    fi
    if ! ./lintendo destroy; then
      echo "Cleanup failed; recovery state at $LINTENDO_STATE_DIR" >&2
      if [ "$original_status" -ne 0 ]; then exit "$original_status"; fi
      exit 1
    fi
  fi
  rm -rf -- "$LINTENDO_STATE_DIR"
  exit "$original_status"
}
trap cleanup EXIT
for quest in "${quests[@]}"; do
  printf '\n=== %s ===\n' "$quest"
  ./lintendo play "$quest" --detach
  instance="$(sed -n 's/^instance_name=//p' "$LINTENDO_STATE_DIR/state")"
  [[ "$instance" =~ ^lintendo-[a-z0-9-]+$ ]]
  if ./lintendo verify; then
    echo "Incident unexpectedly passes verification" >&2
    exit 1
  fi
  case "$quest" in
    linux/silent-service)
      incus exec "$instance" -- sed -i 's/127.0.0.1/0.0.0.0/' /opt/blackmesa/status-server.py
      incus exec "$instance" -- systemctl restart blackmesa.service ;;
    linux/forbidden-config)
      incus exec "$instance" -- chown root:blackmesa /etc/blackmesa/telemetry.conf
      incus exec "$instance" -- chmod 0640 /etc/blackmesa/telemetry.conf
      incus exec "$instance" -- systemctl restart telemetry.service ;;
    linux/restless-worker)
      incus exec "$instance" -- sed -i 's/BLACKMESA_WORKER_MODE=crash/BLACKMESA_WORKER_MODE=process/' /etc/blackmesa/worker.env
      incus exec "$instance" -- systemctl restart restless-worker.service ;;
    docker/unreachable-database)
      incus exec "$instance" -- docker network connect blackmesa-payments payments-api
      incus exec "$instance" -- docker network disconnect blackmesa-isolated payments-api ;;
    docker/read-only-reports)
      incus exec "$instance" -- docker rm -f report-worker
      incus exec "$instance" -- docker run -d --name report-worker --mount type=bind,src=/var/lib/blackmesa/reports,dst=/reports inventory-report-worker:local ;;
    networking/unresolved-service)
      incus exec "$instance" -- sed -i 's/^127\.0\.0\.2 inventory\.lintendo\.test$/127.0.0.1 inventory.lintendo.test/' /etc/hosts ;;
    linux/stalled-timer)
      incus exec "$instance" -- systemctl enable --now inventory-refresh.timer ;;
    networking/misdirected-proxy)
      incus exec "$instance" -- sed -i 's/127.0.0.1:8082/127.0.0.1:8081/' /etc/nginx/sites-available/inventory
      incus exec "$instance" -- systemctl reload nginx.service ;;
    *) echo "No known smoke-test repair for $quest" >&2; exit 2 ;;
  esac
  passed=0
  for _ in {1..10}; do
    if ./lintendo verify; then passed=1; break; fi
    sleep 1
  done
  [ "$passed" = 1 ] || { echo "Verification failed after repair: $quest" >&2; exit 1; }
  if [ "$quest" = linux/stalled-timer ]; then
    # An enabled timer must keep working after an actual guest restart.
    incus restart "$instance"
    restarted=0
    for _ in {1..15}; do
      if ./lintendo verify; then restarted=1; break; fi
      sleep 2
    done
    [ "$restarted" = 1 ] || { echo 'Timer failed after guest restart' >&2; exit 1; }
    echo 'PASS: timer persists after restart'
  fi
  ./lintendo destroy
  [ ! -f "$LINTENDO_STATE_DIR/state" ]
  remaining="$(incus list "$instance" --format csv -c n)"
  if grep -Fxq -- "$instance" <<< "$remaining"; then
    echo "Instance still exists after successful destroy: $instance" >&2
    exit 1
  fi
  printf 'PASS: %s\n' "$quest"
done
