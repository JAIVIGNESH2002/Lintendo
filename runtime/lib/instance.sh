#!/usr/bin/env bash

lintendo_require_incus() {
  command -v incus >/dev/null 2>&1 || lintendo_die "incus CLI not found"
}

# V0 always targets the local Incus daemon on the selected Linux machine.
# Pin the project for the entire operation, including scenario host scripts.
lintendo_select_project() {
  local project projects
  project="${INCUS_PROJECT:-}"
  if [ -z "$project" ]; then
    # Incus 6.0 has no project get-current subcommand. Its CSV list
    # annotates the current project in the first column; pin the locale.
    projects="$(LC_ALL=C incus project list local: --format csv)" || return
    project="$(awk -F, '$1 ~ / \(current\)$/ { sub(/ \(current\)$/, "", $1); print $1 }' <<< "$projects")"
  fi
  [[ "$project" =~ ^[a-zA-Z0-9][a-zA-Z0-9_.-]*$ ]] || {
    printf 'Could not identify a valid local Incus project\n' >&2
    return 1
  }
  printf '%s\n' "$project"
}

lintendo_instance_name() {
  local scenario_id="$1"
  local slug short
  slug="${scenario_id##*/}"
  slug="$(printf '%s' "$slug" | tr -cs 'a-zA-Z0-9-' '-' | tr 'A-Z' 'a-z' | sed 's/^-//; s/-$//')"
  slug="${slug:0:28}"
  short="$(date +%s)-$$-$RANDOM"
  printf 'lintendo-%s-%s\n' "$slug" "$short"
}

lintendo_create_instance() {
  local image="$1"
  local name="$2"
  local session="$3"
  shift 3

  local capability
  local -a launch_args=("-c" "user.lintendo.session=$session")
  for capability in "$@"; do
    case "$capability" in
      nesting)
        launch_args+=("-c" "security.nesting=true")
        ;;
      *)
        lintendo_die "unknown environment capability: $capability"
        ;;
    esac
  done

  incus launch "$image" "local:$name" "${launch_args[@]}" >/dev/null
}

lintendo_wait_ready() {
  local name="$1"
  local attempt
  for attempt in $(seq 1 60); do
    if incus exec "local:$name" -- test -x /bin/bash >/dev/null 2>&1; then
      return 0
    fi
    sleep 2
  done
  return 1
}

lintendo_ip_from_interface() {
  local name="$1"
  local interface="$2"
  incus exec "local:$name" -- sh -c 'ip -4 -o addr show dev "$1" scope global 2>/dev/null | while read -r _ _ _ cidr _; do ip="${cidr%/*}"; case "$ip" in 127.*|"") ;; *) printf "%s\n" "$ip"; exit 0 ;; esac; done' sh "$interface" 2>/dev/null || true
}

lintendo_ip_from_any_interface() {
  local name="$1"
  incus exec "local:$name" -- sh -c 'ip -4 -o addr show scope global 2>/dev/null | while read -r _ _ _ cidr _; do ip="${cidr%/*}"; case "$ip" in 127.*|"") ;; *) printf "%s\n" "$ip"; exit 0 ;; esac; done' 2>/dev/null || true
}

lintendo_instance_ip() {
  local name="$1"
  local ip
  ip="$(lintendo_ip_from_interface "$name" "${LINTENDO_INSTANCE_INTERFACE:-eth0}")"
  if [ -z "$ip" ]; then
    ip="$(lintendo_ip_from_any_interface "$name")"
  fi
  [ -n "$ip" ] || return 1
  printf '%s\n' "$ip"
}

lintendo_wait_instance_ip() {
  local name="$1"
  local timeout="${LINTENDO_IP_TIMEOUT_SECONDS:-60}"
  local interval="${LINTENDO_IP_POLL_INTERVAL_SECONDS:-2}"
  local elapsed=0
  local ip
  [[ "$timeout" =~ ^[1-9][0-9]*$ && "$interval" =~ ^[1-9][0-9]*$ ]] || {
    printf 'IPv4 timeout and poll interval must be positive integers\n' >&2
    return 1
  }

  while [ "$elapsed" -lt "$timeout" ]; do
    ip="$(lintendo_instance_ip "$name" || true)"
    if [ -n "$ip" ]; then
      printf '%s\n' "$ip"
      return 0
    fi
    sleep "$interval"
    elapsed=$((elapsed + interval))
  done

  printf 'timed out after %ss waiting for non-loopback IPv4 address on %s\n' "$timeout" "$name" >&2
  printf 'network interfaces reported by guest:\n' >&2
  incus exec "local:$name" -- ip -4 -o addr show >&2 2>/dev/null || printf '  unable to inspect guest IPv4 addresses\n' >&2
  return 1
}

lintendo_install_packages() {
  local name="$1"
  shift
  [ "$#" -gt 0 ] || return 0

  local pkg
  for pkg in "$@"; do
    case "$pkg" in
      ''|-*|*[!a-zA-Z0-9+_.:-]*)
        lintendo_die "unsafe package name in scenario manifest: $pkg"
        ;;
    esac
  done

  incus exec "local:$name" -- bash -lc 'apt-get update && DEBIAN_FRONTEND=noninteractive apt-get install -y "$@"' bash "$@"
}

lintendo_push_assets() {
  local name="$1"
  local assets_dir="$2"
  local asset
  incus exec "local:$name" -- mkdir -p /opt/blackmesa || return
  for asset in "$assets_dir"/*; do
    [ -f "$asset" ] || continue
    incus file push "$asset" "local:$name/opt/blackmesa/$(basename "$asset")" >/dev/null || return
  done
}

lintendo_exec_guest_script() {
  local name="$1"
  local script="$2"
  local ip="$3"
  incus exec "local:$name" \
    --env "LINTENDO_INSTANCE_NAME=$name" \
    --env "LINTENDO_INSTANCE_IP=$ip" \
    -- bash -s < "$script"
}

# 0: owned instance exists. 1: confirmed absent. 2: unsafe/unknown.
# Never interpret a failed daemon request or missing token as absence.
lintendo_check_owned_instance() {
  local name="$1" session="$2"
  local names actual
  names="$(incus list local: "$name" --format csv -c n)" || {
    printf 'Could not query local Incus project; state retained\n' >&2
    return 2
  }
  if ! grep -Fxq -- "$name" <<< "$names"; then
    return 1
  fi
  actual="$(incus config get "local:$name" user.lintendo.session)" || {
    printf 'Could not read ownership marker; state retained\n' >&2
    return 2
  }
  if [ -z "$session" ] || [ "$actual" != "$session" ]; then
    printf 'Instance ownership mismatch for %s; refusing to operate\n' "$name" >&2
    return 2
  fi
}

lintendo_require_owned_instance() {
  lintendo_check_owned_instance "$1" "$2" ||
    lintendo_die "owned quest instance is unavailable; state retained"
}

lintendo_destroy_instance() {
  local name="$1" session="$2" result
  if lintendo_check_owned_instance "$name" "$session"; then
    incus delete --force "local:$name" >/dev/null || return
    # Confirm deletion; a new same-name instance is not ours to delete.
    local remaining
    remaining="$(incus list local: "$name" --format csv -c n)" || return
    if grep -Fxq -- "$name" <<< "$remaining"; then
      printf 'Instance name still exists after deletion; state retained\n' >&2
      return 1
    fi
  else
    result=$?
    [ "$result" -eq 1 ] || return "$result"
  fi
}
