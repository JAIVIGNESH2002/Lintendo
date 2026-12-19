#!/usr/bin/env bash

lintendo_die() {
  printf 'error: %s\n' "$*" >&2
  exit 1
}

lintendo_state_dir() {
  printf '%s\n' "${LINTENDO_STATE_DIR:-${XDG_STATE_HOME:-$HOME/.local/state}/lintendo}"
}

lintendo_state_file() {
  printf '%s/state\n' "$(lintendo_state_dir)"
}

lintendo_repo_root() {
  printf '%s\n' "$LINTENDO_ROOT"
}

lintendo_scenario_path() {
  local scenario_id="$1"
  [[ "$scenario_id" =~ ^[a-z0-9]+(-[a-z0-9]+)*/[a-z0-9]+(-[a-z0-9]+)*$ ]] || return 1
  printf '%s/scenarios/%s\n' "$(lintendo_repo_root)" "$scenario_id"
}

lintendo_yaml_scalar() {
  local file="$1"
  local key="$2"
  awk -F ':' -v key="$key" '
    $1 == key {
      sub(/^[^:]*:[[:space:]]*/, "")
      gsub(/^"|"$/, "")
      print
      exit
    }
  ' "$file"
}

lintendo_yaml_packages() {
  local file="$1"
  awk '
    /^[[:space:]]*packages:[[:space:]]*$/ { in_packages=1; next }
    in_packages && /^[[:space:]]*-[[:space:]]*/ {
      sub(/^[[:space:]]*-[[:space:]]*/, "")
      print
      next
    }
    in_packages && /^[^[:space:]-]/ { exit }
  ' "$file"
}

lintendo_yaml_capabilities() {
  local file="$1"
  awk '
    /^[[:space:]]*environment:[[:space:]]*$/ { in_environment=1; next }
    in_environment && /^[^[:space:]]/ { in_environment=0; in_capabilities=0 }
    in_environment && /^[[:space:]]*capabilities:[[:space:]]*$/ { in_capabilities=1; next }
    in_capabilities && /^[[:space:]]*-[[:space:]]*/ {
      sub(/^[[:space:]]*-[[:space:]]*/, "")
      print
      next
    }
    in_capabilities && /^[[:space:]]*[A-Za-z0-9_-]+:/ { in_capabilities=0 }
  ' "$file"
}

lintendo_validate_capabilities() {
  local manifest="$1"
  local capability
  while IFS= read -r capability; do
    case "$capability" in
      ""|nesting)
        ;;
      *)
        lintendo_die "unknown environment capability: $capability"
        ;;
    esac
  done < <(lintendo_yaml_capabilities "$manifest")
}

lintendo_yaml_block() {
  local file="$1"
  local key="$2"
  awk -v key="$key" '
    $0 ~ "^" key ":[[:space:]]*\\|[[:space:]]*$" { in_block=1; next }
    in_block && /^[^[:space:]]/ { exit }
    in_block {
      sub(/^  /, "")
      print
    }
  ' "$file"
}

lintendo_validate_scenario() {
  local scenario_dir="$1"
  local manifest="$scenario_dir/quest.yaml"

  [ -d "$scenario_dir" ] || lintendo_die "scenario not found: $scenario_dir"
  [ -f "$manifest" ] || lintendo_die "missing quest.yaml"

  local required=(
    "guest/setup.sh"
    "guest/baseline.sh"
    "guest/inject.sh"
    "host/baseline.sh"
    "host/incident-check.sh"
    "host/verify.sh"
  )

  local item
  for item in "${required[@]}"; do
    [ -f "$scenario_dir/$item" ] || lintendo_die "missing scenario file: $item"
  done

  local id image
  id="$(lintendo_yaml_scalar "$manifest" id)"
  image="$(lintendo_yaml_scalar "$manifest" image)"
  lintendo_scenario_path "$id" >/dev/null || lintendo_die "quest.yaml missing or invalid id"
  [[ "$image" =~ ^[a-zA-Z0-9][a-zA-Z0-9._:/-]*$ ]] || lintendo_die "quest.yaml missing or invalid image"
  [ -d "$scenario_dir/assets" ] || lintendo_die "missing scenario assets directory"
  local pkg
  while IFS= read -r pkg; do
    [[ "$pkg" =~ ^[a-zA-Z0-9][a-zA-Z0-9+_.:-]*$ ]] || lintendo_die "unsafe package name in scenario manifest: $pkg"
  done < <(lintendo_yaml_packages "$manifest")
  lintendo_validate_capabilities "$manifest"
}

# State is data, never executable shell. Derive the scenario path from its ID
# so existing state files remain readable even when the checkout is moved.
lintendo_load_state() {
  local file key value
  file="$(lintendo_state_file)"
  [ -e "$file" ] || return 1
  [ -f "$file" ] && [ ! -L "$file" ] || lintendo_die "invalid state file: $file"
  scenario_id= instance_name= started_at= phase=ready scenario_path= incus_project= session_id=
  while IFS='=' read -r key value; do
    case "$key" in
      scenario_id) scenario_id="$value" ;;
      instance_name) instance_name="$value" ;;
      started_at) started_at="$value" ;;
      phase) phase="$value" ;;
      incus_project) incus_project="$value" ;;
      session_id) session_id="$value" ;;
      scenario_path) ;; # Legacy field; intentionally not trusted.
      *) lintendo_die "unrecognized state field: $key" ;;
    esac
  done < "$file"
  scenario_path="$(lintendo_scenario_path "$scenario_id")" || lintendo_die "invalid scenario ID in state"
  [[ "$instance_name" =~ ^lintendo-[a-z0-9-]+$ ]] || lintendo_die "invalid instance name in state"
  [[ "$started_at" =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}Z$ ]] || lintendo_die "invalid start time in state"
  case "$phase" in preparing|ready) ;; *) lintendo_die "invalid phase in state" ;; esac
  # Both fields are absent only in legacy state. Never accept partial ownership.
  if [ -n "$incus_project" ] || [ -n "$session_id" ]; then
    [[ "$incus_project" =~ ^[a-zA-Z0-9][a-zA-Z0-9_.-]*$ ]] || lintendo_die "invalid Incus project in state"
    [[ "$session_id" =~ ^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$ ]] || lintendo_die "invalid session ID in state"
  fi
}

lintendo_state_lock() {
  local dir
  dir="$(lintendo_state_dir)"
  command -v flock >/dev/null 2>&1 || lintendo_die "flock is required (util-linux)"
  (umask 077; mkdir -p "$dir") || lintendo_die "cannot create state directory"
  exec {LINTENDO_LOCK_FD}>>"$dir/lock" || lintendo_die "cannot open state lock"
  flock -n "$LINTENDO_LOCK_FD" || lintendo_die "another quest operation is running"
}

lintendo_write_state() {
  local scenario_id="$1"
  local instance_name="$2"
  local started_at="$3"
  local phase="$4"
  local project="$5" session="$6"
  local dir file temp
  dir="$(lintendo_state_dir)"
  file="$(lintendo_state_file)"
  (umask 077; mkdir -p "$dir") || return
  temp="$(mktemp "$dir/.state.XXXXXX")" || return
  if ! printf 'scenario_id=%s\ninstance_name=%s\nstarted_at=%s\nphase=%s\nincus_project=%s\nsession_id=%s\n' \
      "$scenario_id" "$instance_name" "$started_at" "$phase" "$project" "$session" > "$temp" ||
      ! mv -fT "$temp" "$file"; then
    rm -f "$temp"
    return 1
  fi
}

lintendo_clear_state() {
  rm -f "$(lintendo_state_file)"
}

lintendo_require_active_state() {
  lintendo_load_state || lintendo_die "no active quest state found"
}

lintendo_bind_state_scope() {
  [ -n "$incus_project" ] && [ -n "$session_id" ] ||
    lintendo_die "legacy state has no ownership proof; inspect status and recover manually (see runtime/README.md)"
  # Ignore changed caller project selection. The persisted project is authoritative.
  export INCUS_PROJECT="$incus_project"
}

lintendo_require_ready_state() {
  lintendo_require_active_state
  [ "$phase" = ready ] || lintendo_die "quest initialization did not finish; use destroy to clean up"
}

lintendo_list() {
  local manifest id title validation
  for manifest in "$LINTENDO_ROOT"/scenarios/*/*/quest.yaml; do
    [ -f "$manifest" ] || continue
    id="$(lintendo_yaml_scalar "$manifest" id)"
    title="$(lintendo_yaml_scalar "$manifest" name)"
    validation="$(lintendo_yaml_scalar "$manifest" validation)"
    printf '%s\t%s%s\n' "$id" "$title" "${validation:+ [$validation]}"
  done
}

lintendo_describe() {
  local id="$1" dir manifest
  dir="$(lintendo_scenario_path "$id")" || lintendo_die "invalid scenario id: $id"
  lintendo_validate_scenario "$dir"
  manifest="$dir/quest.yaml"
  [ "$(lintendo_yaml_scalar "$manifest" id)" = "$id" ] || lintendo_die "scenario id mismatch"
  printf '%s\n\n' "$(lintendo_yaml_scalar "$manifest" name)"
  lintendo_yaml_block "$manifest" mission
  local validation
  validation="$(lintendo_yaml_scalar "$manifest" validation)"
  if [ -n "$validation" ]; then printf 'Validation: %s\n' "$validation"; fi
}
