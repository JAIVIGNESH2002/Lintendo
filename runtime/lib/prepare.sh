#!/usr/bin/env bash

lintendo_prepare() {
  local apply="${1:-0}"
  # Restrict automated host changes to the distribution we target.
  [ "$(uname -s)" = Linux ] || lintendo_die "host preparation requires Linux"
  [ "$(uname -m)" = x86_64 ] || lintendo_die "automated preparation supports x86_64 only"
  [ -r /etc/os-release ] || lintendo_die "could not identify host distribution"
  local os version
  os="$(awk -F= '$1=="ID" {gsub(/"/,"",$2); print $2}' /etc/os-release)"
  version="$(awk -F= '$1=="VERSION_ID" {gsub(/"/,"",$2); print $2}' /etc/os-release)"
  [ "$os" = debian ] && [ "$version" = 13 ] || lintendo_die "automated preparation supports Debian 13 only; use manual setup for other hosts"
  local user
  user="$(id -un)"
  [ "$(id -u)" != 0 ] || lintendo_die "run prepare as the intended non-root learner user"
  local -a packages=()
  local fresh=0
  command -v incus >/dev/null || { packages+=(incus); fresh=1; }
  command -v wget >/dev/null || packages+=(wget)
  command -v flock >/dev/null || packages+=(util-linux)
  printf 'Preparation plan for %s on Debian 13:\n' "$user"
  if [ "${#packages[@]}" -gt 0 ]; then
    printf '  Install missing packages: %s\n' "${packages[*]}"
  else
    printf '  Required packages present.\n'
  fi
  printf '  Ensure the learner belongs to incus-admin (root-equivalent access).\n'
  if [ "$fresh" = 1 ]; then
    printf '  Initialize newly installed local Incus with a directory storage pool.\n'
  else
    printf '  Leave existing Incus configuration unchanged.\n'
  fi
  printf '  Reconnect after group changes and run machine doctor.\n'
  if [ "$apply" != 1 ]; then
    printf '\nNo changes made. Re-run with --apply on a dedicated lab host to execute.\n'
    return
  fi
  command -v sudo >/dev/null || lintendo_die "sudo required for preparation"
  if [ "${#packages[@]}" -gt 0 ]; then
    sudo apt-get update || return
    sudo apt-get install -y "${packages[@]}" || return
  fi
  # Do not reconfigure an existing installation, including a partial one.
  # Check for any existing pools or instances before automatic initialization
  # even when the CLI was absent at the start of this invocation.
  if [ "$fresh" = 1 ]; then
    local pools instances networks profiles default_profile
    pools="$(sudo incus --force-local storage list --format csv)" || return
    instances="$(sudo incus --force-local list --all-projects --format csv)" || return
    networks="$(sudo incus --force-local network list --format csv)" || return
    profiles="$(sudo incus --force-local profile list --format csv | cut -d, -f1)" || return
    default_profile="$(sudo incus --force-local profile show default)" || return
    if [ -z "$pools" ] && [ -z "$instances" ] &&
       ! awk -F, '$3 == "YES" {found=1} END {exit !found}' <<< "$networks" && [ "$profiles" = default ] &&
       grep -Fxq "config: {}" <<< "$default_profile" &&
       grep -Fxq "devices: {}" <<< "$default_profile"; then
      sudo incus --force-local admin init --auto --storage-backend=dir || return
    else
      printf 'Existing Incus configuration detected; skipping initialization.\n'
    fi
  fi
  if ! id -nG "$user" | grep -qw incus-admin; then
    sudo usermod -aG incus-admin "$user" || return
  fi
  printf 'Preparation actions completed. Start a new SSH session and run machine doctor.\n'
  printf 'If storage/networking are missing, configure Incus manually; existing settings will not be overwritten.\n'
}
