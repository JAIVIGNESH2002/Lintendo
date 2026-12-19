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
incus list local: --format csv >/dev/null
# Always isolate test state from the learner's active quest.
LINTENDO_STATE_DIR="$(mktemp -d)"
export LINTENDO_STATE_DIR
cleanup() {
  local original_status=$?
  if [ -f "$LINTENDO_STATE_DIR/state" ]; then
    if [ "$original_status" -ne 0 ] && [ "${LINTENDO_SMOKE_DIAGNOSTICS:-0}" = 1 ]; then
      local failed_name failed_project failed_session
      failed_name="$(sed -n 's/^instance_name=//p' "$LINTENDO_STATE_DIR/state")"
      failed_project="$(sed -n 's/^incus_project=//p' "$LINTENDO_STATE_DIR/state")"
      failed_session="$(sed -n 's/^session_id=//p' "$LINTENDO_STATE_DIR/state")"
      if [[ "$failed_name" =~ ^lintendo-[a-z0-9-]+$ && "$failed_project" =~ ^[a-zA-Z0-9][a-zA-Z0-9_.-]*$ && "$failed_session" =~ ^[a-f0-9-]{36}$ ]] &&
          [ "$(INCUS_PROJECT="$failed_project" incus config get "local:$failed_name" user.lintendo.session 2>/dev/null)" = "$failed_session" ]; then
        printf '\nDiagnostic for %s (before cleanup):\n' "$failed_name" >&2
        INCUS_PROJECT="$failed_project" incus info "local:$failed_name" --show-log >&2 || true
        INCUS_PROJECT="$failed_project" incus exec "local:$failed_name" -- journalctl -b -n 100 --no-pager >&2 || true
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
  name="$(sed -n 's/^instance_name=//p' "$LINTENDO_STATE_DIR/state")"
  project="$(sed -n 's/^incus_project=//p' "$LINTENDO_STATE_DIR/state")"
  session="$(sed -n 's/^session_id=//p' "$LINTENDO_STATE_DIR/state")"
  [[ "$name" =~ ^lintendo-[a-z0-9-]+$ && "$project" =~ ^[a-zA-Z0-9][a-zA-Z0-9_.-]*$ && "$session" =~ ^[a-f0-9-]{36}$ ]]
  instance="local:$name"
  export INCUS_PROJECT="$project"
  [ "$(incus config get "$instance" user.lintendo.session)" = "$session" ]
  if [ "${LINTENDO_SMOKE_ISOLATION:-0}" = 1 ]; then
    python3 tests/integration/isolation_audit.py "$name" "$quest"
  fi
  if [ "$quest" = linux/silent-service ]; then
    # Only corrupt our private test state, never the actual guest metadata.
    cp "$LINTENDO_STATE_DIR/state" "$LINTENDO_STATE_DIR/state.good"
    sed -i 's/^session_id=.*/session_id=00000000-0000-0000-0000-000000000000/' "$LINTENDO_STATE_DIR/state"
    mismatch_status=0
    ./lintendo destroy || mismatch_status=$?
    mv "$LINTENDO_STATE_DIR/state.good" "$LINTENDO_STATE_DIR/state"
    [ "$mismatch_status" -ne 0 ] || { echo 'Wrong ownership token allowed destruction' >&2; exit 1; }
    [ "$(incus config get "$instance" user.lintendo.session)" = "$session" ]
    echo 'PASS: wrong ownership token refused'
  fi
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
  if [ "$quest" = linux/silent-service ] && [ "$project" != default ]; then
    # Caller selection must not redirect verification or destruction.
    INCUS_PROJECT=default ./lintendo verify
    echo 'PASS: persisted project used despite caller override'
  fi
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
  if [ "${LINTENDO_SMOKE_ISOLATION:-0}" = 1 ]; then
    python3 tests/integration/isolation_audit.py "$name" "$quest"
  fi
  INCUS_PROJECT=default ./lintendo destroy
  [ ! -f "$LINTENDO_STATE_DIR/state" ]
  remaining="$(incus list local: "$name" --format csv -c n)"
  if grep -Fxq -- "$name" <<< "$remaining"; then
    echo "Instance still exists after successful destroy: $instance" >&2
    exit 1
  fi
  printf 'PASS: %s\n' "$quest"
done
