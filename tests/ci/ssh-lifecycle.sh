#!/usr/bin/env bash
# Creates a loopback-only test sshd on a disposable GitHub-hosted VM.
set -euo pipefail
if [ "${GITHUB_ACTIONS:-}" != true ] || [ "${RUNNER_ENVIRONMENT:-}" != github-hosted ] ||
    [ "${LINTENDO_RUN_INCUS_TESTS:-}" != 1 ]; then
  echo 'Refusing SSH integration outside a disposable GitHub-hosted runner.' >&2
  exit 2
fi
cd "$(dirname "$0")/../.."
# A fresh runner, not a shared lab, is required.
[ -z "$(sudo incus list --all-projects --format csv)" ]
if [ ! -x /usr/sbin/sshd ]; then
  sudo apt-get install -y openssh-server
  sudo systemctl stop ssh.socket ssh.service || true
fi
sudo mkdir -p /run/sshd
work="$(mktemp -d "$HOME/.lintendo-ci-ssh.XXXXXX")"
port=22222
cleanup() {
  local status=$?
  if [ -f "$work/sshd.pid" ]; then
    sudo kill "$(cat "$work/sshd.pid")" || true
  fi
  if [ "$status" -ne 0 ]; then
    sudo tail -n 80 "$work/sshd.log" || true
    echo "Recovery state (disposable runner): $work/state"
  else
    rm -rf -- "$work"
  fi
}
trap cleanup EXIT
ssh-keygen -q -t ed25519 -N '' -f "$work/host"
ssh-keygen -q -t ed25519 -N '' -f "$work/client"
cp "$work/client.pub" "$work/authorized_keys"
chmod 600 "$work/authorized_keys"
printf '[127.0.0.1]:%s %s\n' "$port" "$(cat "$work/host.pub")" > "$work/known_hosts"
cat > "$work/sshd_config" <<CONFIG
Port $port
ListenAddress 127.0.0.1
HostKey $work/host
PidFile $work/sshd.pid
AuthorizedKeysFile $work/authorized_keys
AllowUsers $(id -un)
StrictModes yes
PubkeyAuthentication yes
PasswordAuthentication no
KbdInteractiveAuthentication no
PermitRootLogin no
PermitTTY yes
DisableForwarding yes
PermitUserEnvironment no
UsePAM yes
PrintMotd no
PrintLastLog no
LogLevel VERBOSE
CONFIG
sudo /usr/sbin/sshd -t -f "$work/sshd_config"
sudo /usr/sbin/sshd -f "$work/sshd_config" -E "$work/sshd.log"
python3 tests/integration/ssh-lifecycle.py "$work" "$port"
