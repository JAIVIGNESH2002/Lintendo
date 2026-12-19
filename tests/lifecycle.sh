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
unset INCUS_PROJECT
export LINTENDO_IP_TIMEOUT_SECONDS=2
export LINTENDO_IP_POLL_INTERVAL_SECONDS=1
cat > "$tmpdir/bin/incus" <<'MOCK'
#!/usr/bin/env bash
set -eu
printf '%s\n' "$*" >> "$MOCK_DIR/calls"
mode="${MODE:-healthy}"
# All instance operations must be scoped to the persisted project.
if [ "$1" != project ] && [ "${INCUS_PROJECT:-}" != "test-lab" ]; then
  printf 'incorrect project %s\n' "${INCUS_PROJECT:-}" >&2
  exit 1
fi
case "$1" in
  project) [ "$*" = "project list local: --format csv" ] || exit 1
    printf 'default,YES,YES,YES,YES,YES,NO,Default,1\ntest-lab (current),YES,YES,YES,YES,NO,NO,Test,0\n'
    exit ;;
  list)
    [ "$2" = local: ] || exit 1
    [ "$mode" != offline ] || exit 1
    if [ -f "$MOCK_DIR/instance" ]; then cat "$MOCK_DIR/instance"; fi
    exit 0 ;;
  info) test -f "$MOCK_DIR/instance"; exit ;;
  launch)
    [[ "$3" == local:lintendo-* ]] || exit 1
    printf '%s\n' "${3#local:}" > "$MOCK_DIR/instance"
    [ "$4" = '-c' ] && [[ "$5" == user.lintendo.session=* ]] || exit 1
    printf '%s\n' "${5#user.lintendo.session=}" > "$MOCK_DIR/owner"
    if [ "$mode" = collision-after-list ]; then
      printf 'other-owner\n' > "$MOCK_DIR/owner"
      exit 1
    fi
    [ "$mode" != launch-fail ]; exit ;;
  config)
    [ "$2" = get ] && [[ "$3" == local:lintendo-* ]] && [ "$4" = user.lintendo.session ] || exit 1
    [ "$mode" != config-fail ] || exit 1
    cat "$MOCK_DIR/owner"; exit ;;
  delete)
    [ "$mode" != delete-fail ] || exit 1
    [[ "$3" == local:lintendo-* ]] || exit 1
    rm -f "$MOCK_DIR/instance" "$MOCK_DIR/injected" "$MOCK_DIR/owner"
    exit ;;
  file) [[ "$4" == local:lintendo-* ]] && [ "$mode" != push-fail ]; exit ;;
  exec)
    [[ "$2" == local:lintendo-* ]] || exit 1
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
grep -q '^incus_project=test-lab$' "$LINTENDO_STATE_DIR/state"
grep -q "^session_id=$(cat "$MOCK_DIR/owner")$" "$LINTENDO_STATE_DIR/state"
./lintendo status | grep 'Phase: ready'
expect_failure ./lintendo play "$quest" --detach
expect_failure ./lintendo verify
touch "$tmpdir/repaired"
# Caller project changes must not redirect the operation.
INCUS_PROJECT=unrelated ./lintendo verify | grep 'INCIDENT RESOLVED'
# Existing same-name instance with a different marker is never operated on.
cp "$MOCK_DIR/owner" "$tmpdir/expected-owner"
printf 'unrelated\n' > "$MOCK_DIR/owner"
: > "$tmpdir/calls"
expect_failure ./lintendo verify
expect_failure ./lintendo resume
expect_failure ./lintendo destroy
grep -q 'ownership mismatch' "$tmpdir/output"
[ -f "$LINTENDO_STATE_DIR/state" ] && [ -f "$MOCK_DIR/instance" ]
if grep -Eq '^(delete|exec) ' "$tmpdir/calls"; then exit 1; fi
mv "$tmpdir/expected-owner" "$MOCK_DIR/owner"
./lintendo verify | grep 'INCIDENT RESOLVED'
printf 'n\n' | ./lintendo resume >/dev/null
[ -f "$LINTENDO_STATE_DIR/state" ]
# A closed input stream never authorizes verification or destruction.
./lintendo resume </dev/null >/dev/null
[ -f "$LINTENDO_STATE_DIR/state" ]
printf 'y\n' | ./lintendo resume >/dev/null
[ -f "$LINTENDO_STATE_DIR/state" ]
# Check state is retained when deletion/access fails.
export MODE=offline
expect_failure ./lintendo destroy
[ -f "$LINTENDO_STATE_DIR/state" ]
export MODE=config-fail
expect_failure ./lintendo destroy
[ -f "$LINTENDO_STATE_DIR/state" ]
export MODE=delete-fail
expect_failure ./lintendo destroy
[ -f "$LINTENDO_STATE_DIR/state" ]
export MODE=healthy
./lintendo destroy
[ ! -f "$LINTENDO_STATE_DIR/state" ]
rm -f "$tmpdir/repaired"
# A name collision after the preflight cannot be cleaned up as our own.
export MODE=collision-after-list
expect_failure ./lintendo play "$quest" --detach
[ -f "$LINTENDO_STATE_DIR/state" ] && [ -f "$MOCK_DIR/instance" ]
expect_failure ./lintendo destroy
[ -f "$MOCK_DIR/instance" ]
# Remove only the disposable mock files before the next test.
rm "$LINTENDO_STATE_DIR/state" "$MOCK_DIR/instance" "$MOCK_DIR/owner"
# Interactive initialization failure with no answer retains the environment.
export MODE=apt-fail
expect_failure ./lintendo play "$quest" </dev/null
grep -q '^phase=preparing$' "$LINTENDO_STATE_DIR/state"
[ -f "$MOCK_DIR/instance" ]
export MODE=healthy
./lintendo destroy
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
./lintendo status | grep 'legacy state'
expect_failure ./lintendo destroy
grep -q 'legacy state' "$tmpdir/output"
expect_failure ./lintendo resume
expect_failure ./lintendo verify
[ -f "$LINTENDO_STATE_DIR/state" ]
printf 'evil=$(touch %s/executed)\n' "$tmpdir" >> "$LINTENDO_STATE_DIR/state"
expect_failure ./lintendo status
[ ! -e "$tmpdir/executed" ]
echo 'Lifecycle tests passed.'
