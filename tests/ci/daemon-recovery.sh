#!/usr/bin/env bash
# Stops the local Incus daemon: only on a fresh, disposable CI runner.
set -euo pipefail
if [ "${GITHUB_ACTIONS:-}" != true ] || [ "${RUNNER_ENVIRONMENT:-}" != github-hosted ] ||
    [ "${LINTENDO_RUN_INCUS_TESTS:-}" != 1 ]; then
  echo 'Refusing daemon outage test outside an opted-in GitHub-hosted runner.' >&2
  exit 2
fi
cd "$(dirname "$0")/../.."
[ -z "$(sudo incus list local: --all-projects --format csv)" ] || {
  echo 'Refusing outage on a runner with existing instances.' >&2
  exit 2
}
export INCUS_PROJECT=default
LINTENDO_STATE_DIR="$(mktemp -d)"
export LINTENDO_STATE_DIR LINTENDO_PRESERVE_ON_FAILURE=1
restart_needed=0
active_sockets=()
restore_daemon() {
  # Restore only sockets that were active before the test.
  if [ "${#active_sockets[@]}" -gt 0 ]; then
    sudo systemctl start "${active_sockets[@]}" || return
  fi
  sudo systemctl start incus.service || return
  sudo incus admin waitready --timeout=60 || return
  restart_needed=0
}
cleanup() {
  local original_status=$?
  if [ "$restart_needed" = 1 ]; then
    if ! restore_daemon; then
      echo "Unable to restore test daemon; state retained at $LINTENDO_STATE_DIR" >&2
      exit 1
    fi
  fi
  if [ -f "$LINTENDO_STATE_DIR/state" ] && ! ./lintendo destroy; then
    echo "Test cleanup failed; state retained at $LINTENDO_STATE_DIR" >&2
    exit 1
  fi
  rm -rf -- "$LINTENDO_STATE_DIR"
  exit "$original_status"
}
trap cleanup EXIT
./lintendo play linux/silent-service --detach
name="$(sed -n 's/^instance_name=//p' "$LINTENDO_STATE_DIR/state")"
session="$(sed -n 's/^session_id=//p' "$LINTENDO_STATE_DIR/state")"
[[ "$name" =~ ^lintendo-[a-z0-9-]+$ && "$session" =~ ^[a-f0-9-]{36}$ ]]
instance="local:$name"
[ "$(incus config get "$instance" user.lintendo.session)" = "$session" ]
# Repair a real service first, so recovery proves more than container existence.
incus exec "$instance" -- sed -i 's/127.0.0.1/0.0.0.0/' /opt/blackmesa/status-server.py
incus exec "$instance" -- systemctl restart blackmesa.service
verify_eventually() {
  for _ in {1..15}; do
    if timeout 20 ./lintendo verify; then return 0; fi
    sleep 2
  done
  return 1
}
verify_eventually
cp "$LINTENDO_STATE_DIR/state" "$LINTENDO_STATE_DIR/state.before"
systemctl is-active --quiet incus.service
# Stop active socket units too, so querying the daemon cannot restart it.
sockets="$(systemctl list-unit-files --type=socket --no-legend 'incus*.socket')"
while read -r unit _; do
  [ -n "$unit" ] || continue
  if systemctl is-active --quiet "$unit"; then active_sockets+=("$unit"); fi
done <<< "$sockets"
restart_needed=1
sudo systemctl stop "${active_sockets[@]}" incus.service
if systemctl is-active --quiet incus.service; then
  echo 'Incus daemon still active' >&2
  exit 1
fi
rc=0
timeout 15 incus list local: --format csv >"$LINTENDO_STATE_DIR/daemon-error" 2>&1 || rc=$?
[ "$rc" -ne 0 ] && [ "$rc" -ne 124 ] || {
  echo 'Expected an explicit daemon connection failure, not a successful query or timeout' >&2
  exit 1
}
echo 'PASS: real local Incus daemon inaccessible'
for op in verify resume destroy; do
  rc=0
  timeout 20 ./lintendo "$op" </dev/null >"$LINTENDO_STATE_DIR/error" 2>&1 || rc=$?
  cat "$LINTENDO_STATE_DIR/error"
  if [ "$rc" -eq 0 ] || [ "$rc" -eq 124 ]; then
    echo "Expected $op to fail explicitly during outage (status $rc)" >&2
    exit 1
  fi
  grep -q 'state retained' "$LINTENDO_STATE_DIR/error"
  cmp "$LINTENDO_STATE_DIR/state.before" "$LINTENDO_STATE_DIR/state"
done
timeout 20 ./lintendo status >"$LINTENDO_STATE_DIR/status" 2>&1
cat "$LINTENDO_STATE_DIR/status"
grep -q 'Phase: ready' "$LINTENDO_STATE_DIR/status"
grep -q 'Instance status unavailable' "$LINTENDO_STATE_DIR/status"
cmp "$LINTENDO_STATE_DIR/state.before" "$LINTENDO_STATE_DIR/state"
if systemctl is-active --quiet incus.service; then
  echo 'Daemon unexpectedly reactivated during outage checks' >&2
  exit 1
fi
echo 'PASS: real daemon outage refuses mutation, reports unavailable, preserves exact state'
restore_daemon
[ "$(incus config get "$instance" user.lintendo.session)" = "$session" ]
cmp "$LINTENDO_STATE_DIR/state.before" "$LINTENDO_STATE_DIR/state"
# Graceful daemon shutdown can stop instances on some configurations.
# Never create a replacement. If necessary start only our existing owned guest.
case "$(incus list local: "$name" --format csv -c s)" in
  RUNNING|Running) ;;
  STOPPED|Stopped) incus start "$instance" ;;
  *) echo 'Owned quest not in a recoverable running/stopped state' >&2; exit 1 ;;
esac
verify_eventually
./lintendo destroy
[ ! -f "$LINTENDO_STATE_DIR/state" ]
[ -z "$(incus list local: "$name" --format csv -c n)" ]
echo 'PASS: daemon restored, same repaired quest verifies, explicit destruction confirmed'
