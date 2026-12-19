#!/usr/bin/env bash
# Sourced by the interactive smoke tests; never use a learner's state dir.
lintendo_interactive_smoke_init() {
  if [ "${LINTENDO_RUN_INCUS_TESTS:-0}" != 1 ]; then
    echo 'Set LINTENDO_RUN_INCUS_TESTS=1 on an isolated Incus lab host.' >&2
    return 2
  fi
  local isolated_state
  isolated_state="$(mktemp -d)" || return
  export LINTENDO_STATE_DIR="$isolated_state"
  trap lintendo_interactive_smoke_cleanup EXIT
}

lintendo_interactive_smoke_cleanup() {
  local original_status=$?
  if [ -f "$LINTENDO_STATE_DIR/state" ]; then
    if ! ./lintendo destroy; then
      printf 'Cleanup failed; recovery state at %s\n' "$LINTENDO_STATE_DIR" >&2
      if [ "$original_status" -ne 0 ]; then exit "$original_status"; fi
      exit 1
    fi
  fi
  rm -rf -- "$LINTENDO_STATE_DIR"
  exit "$original_status"
}
