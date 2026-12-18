#!/usr/bin/env bash
# Run a full CLI lifecycle against a stateful mock; never invokes real Incus.
set -euo pipefail
cd "$(dirname "$0")/.."
tmpdir="$(mktemp -d)"
trap 'rm -rf "$tmpdir"' EXIT
export LINTENDO_STATE_DIR="$tmpdir/state with spaces"
export MOCK_DIR="$tmpdir"
mkdir "$tmpdir/bin"
export PATH="$tmpdir/bin:$PATH"
export LINTENDO_IP_TIMEOUT_SECONDS=2
export LINTENDO_IP_POLL_INTERVAL_SECONDS=1
cat > "$tmpdir/bin/incus" <<'MOCK'
#!/usr/bin/env bash
set -eu
printf '%s\n' "$*" >> "$MOCK_DIR/calls"
mode="${MODE:-healthy}"
case "$1" in
  list)
    [ "$mode" != offline ] || exit 1
    if [ -f "$MOCK_DIR/instance" ]; then cat "$MOCK_DIR/instance"; fi
    exit 0 ;;
  info) test -f "$MOCK_DIR/instance"; exit ;;
  launch)
    printf '%s\n' "$3" > "$MOCK_DIR/instance"
    [ "$mode" != launch-fail ]; exit ;;
  delete)
    [ "$mode" != delete-fail ] || exit 1
    rm -f "$MOCK_DIR/instance" "$MOCK_DIR/injected"
    exit ;;
  file) [ "$mode" != push-fail ]; exit ;;
  exec)
    case "$*" in
      *'ip -4 -o addr show'*) printf '10.0.0.12\n'; exit 0 ;;
      *'apt-get update'*) [ "$mode" != apt-fail ]; exit ;;
      *'bash -s')
        script="$(cat)"
        case "$script" in
          *'expected listener text was not found'*)
            touch "$MOCK_DIR/injected"; [ "$mode" != inject-fail ]; exit ;;
          *'health_ready'*) [ "$mode" != guest-baseline-fail ]; exit ;;
          *) [ "$mode" != setup-fail ]; exit ;;
        esac ;;
      *'is-active'*) printf 'active\n'; exit 0 ;;
    esac ;;
esac
exit 0
MOCK
# Baseline must succeed; incident must fail; a repaired quest succeeds.
cat > "$tmpdir/bin/wget" <<'MOCK'
#!/usr/bin/env bash
set -eu
if [ ! -f "$MOCK_DIR/injected" ]; then
  [ "${MODE:-healthy}" != host-baseline-fail ] || exit 1
elif [ ! -f "$MOCK_DIR/repaired" ] && [ "${MODE:-healthy}" != incident-fail ]; then
  exit 1
fi
printf 'Black Mesa systems operational\n'
MOCK
chmod +x "$tmpdir/bin/"*
quest=linux/silent-service
expect_failure() {
  if "$@" >"$tmpdir/output" 2>&1; then
    echo "unexpected success: $*" >&2; cat "$tmpdir/output" >&2; exit 1
  fi
}
for mode in launch-fail apt-fail push-fail setup-fail guest-baseline-fail host-baseline-fail inject-fail incident-fail; do
  export MODE="$mode"
  : > "$tmpdir/calls"
  expect_failure ./lintendo play "$quest" --detach
  [ ! -e "$LINTENDO_STATE_DIR/state" ]
  [ ! -e "$tmpdir/instance" ]
  if grep -q 'Quest ready' "$tmpdir/output"; then exit 1; fi
  if [ "$mode" = apt-fail ]; then if grep -q '^file push' "$tmpdir/calls"; then exit 1; fi; fi
  if [ "$mode" = host-baseline-fail ]; then [ ! -e "$tmpdir/injected" ]; fi
done
export MODE=healthy
./lintendo list | grep "$quest"
./lintendo describe "$quest" | grep MISSION
expect_failure ./lintendo describe ../invalid
./lintendo play "$quest" --detach > "$tmpdir/output"
grep -q 'Quest ready' "$tmpdir/output"
grep -q '^phase=ready$' "$LINTENDO_STATE_DIR/state"
./lintendo status | grep 'Phase: ready'
expect_failure ./lintendo play "$quest" --detach
expect_failure ./lintendo verify
touch "$tmpdir/repaired"
./lintendo verify | grep 'INCIDENT RESOLVED'
printf 'n\n' | ./lintendo resume >/dev/null
[ -f "$LINTENDO_STATE_DIR/state" ]
# Check state is retained when deletion/access fails.
export MODE=offline
expect_failure ./lintendo destroy
[ -f "$LINTENDO_STATE_DIR/state" ]
export MODE=delete-fail
expect_failure ./lintendo destroy
[ -f "$LINTENDO_STATE_DIR/state" ]
export MODE=healthy
./lintendo destroy
[ ! -f "$LINTENDO_STATE_DIR/state" ]
rm -f "$tmpdir/repaired"
# Interrupted initialization can be recovered, not resumed as a valid quest.
export MODE=apt-fail LINTENDO_PRESERVE_ON_FAILURE=1
expect_failure ./lintendo play "$quest" --detach
grep -q '^phase=preparing$' "$LINTENDO_STATE_DIR/state"
expect_failure ./lintendo resume
expect_failure ./lintendo verify
unset LINTENDO_PRESERVE_ON_FAILURE
export MODE=healthy
./lintendo destroy
# Concurrent mutating commands refuse to run.
(
  flock -n 9
  expect_failure ./lintendo play "$quest" --detach
  grep -q 'another quest operation' "$tmpdir/output"
) 9>"$LINTENDO_STATE_DIR/lock"
# Legacy state is read as data and shell code must never be evaluated.
cat > "$LINTENDO_STATE_DIR/state" <<STATE
scenario_id=$quest
scenario_path=/tmp/old\\ checkout
instance_name=lintendo-silent-service-old
started_at=2026-12-18T12:34:56Z
STATE
./lintendo status | grep 'Phase: ready'
printf 'evil=$(touch %s/executed)\n' "$tmpdir" >> "$LINTENDO_STATE_DIR/state"
expect_failure ./lintendo status
[ ! -e "$tmpdir/executed" ]
echo 'Lifecycle tests passed.'
