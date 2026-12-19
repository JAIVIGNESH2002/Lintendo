#!/usr/bin/env bash
# Exercise all interactive wrappers using a fake runtime, never Incus.
set -euo pipefail
cd "$(dirname "$0")/.."
scratch="$(mktemp -d)"
trap 'rm -rf -- "$scratch"' EXIT
mkdir -p "$scratch/repo/tests/integration" "$scratch/active" "$scratch/temp"
cp tests/integration/*-smoke.sh tests/integration/interactive-common.sh "$scratch/repo/tests/integration/"
printf 'existing learner state\n' > "$scratch/active/state"
export TMPDIR="$scratch/temp"
export SMOKE_LOG="$scratch/log"
export ACTIVE_STATE="$scratch/active"
cat > "$scratch/repo/lintendo" <<'MOCK'
#!/usr/bin/env bash
set -euo pipefail
[ "$LINTENDO_STATE_DIR" != "$ACTIVE_STATE" ]
printf '%s %s\n' "$1" "$LINTENDO_STATE_DIR" >> "$SMOKE_LOG"
case "$1" in
  play)
    printf 'mock instance\n' > "$LINTENDO_STATE_DIR/state"
    exit "${MOCK_PLAY_STATUS:-0}"
    ;;
  destroy)
    [ "${MOCK_DESTROY_FAIL:-0}" = 0 ] || exit 1
    rm "$LINTENDO_STATE_DIR/state"
    ;;
  *) exit 2 ;;
esac
MOCK
chmod +x "$scratch/repo/lintendo"
export LINTENDO_STATE_DIR="$ACTIVE_STATE"
for wrapper in "$scratch"/repo/tests/integration/*-smoke.sh; do
  [ "${wrapper##*/}" != automated-smoke.sh ] || continue
  : > "$SMOKE_LOG"
  rc=0
  LINTENDO_RUN_INCUS_TESTS=0 bash "$wrapper" >/dev/null 2>&1 || rc=$?
  [ "$rc" = 2 ]
  [ ! -s "$SMOKE_LOG" ]
  LINTENDO_RUN_INCUS_TESTS=1 bash "$wrapper" >/dev/null
  [ "$(wc -l < "$SMOKE_LOG")" -eq 2 ]
  grep -q '^play ' "$SMOKE_LOG"
  grep -q '^destroy ' "$SMOKE_LOG"
  [ -z "$(ls -A "$TMPDIR")" ]
  [ "$(cat "$ACTIVE_STATE/state")" = 'existing learner state' ]
done
# A failed temporary directory creation must never fall through to the
# learner's default state. An invalid TMPDIR reliably makes mktemp fail.
rc=0
: > "$SMOKE_LOG"
TMPDIR="$scratch/nonexistent" LINTENDO_RUN_INCUS_TESTS=1 bash "$scratch/repo/tests/integration/silent-service-smoke.sh" >/dev/null 2>&1 || rc=$?
[ "$rc" -ne 0 ]
[ ! -s "$SMOKE_LOG" ]
# A failed play must retain its exit status, and a failed destroy must
# leave recovery state rather than silently reporting success.
wrapper="$scratch/repo/tests/integration/silent-service-smoke.sh"
rc=0
MOCK_PLAY_STATUS=7 LINTENDO_RUN_INCUS_TESTS=1 bash "$wrapper" >/dev/null 2>&1 || rc=$?
[ "$rc" = 7 ]
[ -z "$(ls -A "$TMPDIR")" ]
rc=0
MOCK_DESTROY_FAIL=1 LINTENDO_RUN_INCUS_TESTS=1 bash "$wrapper" >/dev/null 2>&1 || rc=$?
[ "$rc" = 1 ]
[ "$(find "$TMPDIR" -name state -type f | wc -l)" -eq 1 ]
[ "$(cat "$ACTIVE_STATE/state")" = 'existing learner state' ]
echo 'PASS: interactive smoke opt-in, state isolation, and cleanup'
