#!/usr/bin/env bash
# This script is for GitHub-hosted ephemeral Ubuntu runners only.
# It must not be invoked on a learner's existing host.
set -euo pipefail
if [ "${GITHUB_ACTIONS:-}" != true ] || [ "${RUNNER_ENVIRONMENT:-}" != github-hosted ]; then
  echo 'Refusing to modify a non-GitHub-hosted runner.' >&2
  exit 2
fi
sudo apt-get update -o Acquire::Retries=3
sudo apt-get install -y incus wget
sudo systemctl start incus.service
sudo incus admin waitready --timeout=60
# A fresh runner must not have configured storage or instances.
pools="$(sudo incus storage list --format csv)"
instances="$(sudo incus list --all-projects --format csv)"
[ -z "$pools" ] && [ -z "$instances" ]
sudo incus admin init --auto --storage-backend=dir
sudo usermod -aG incus-admin "$(id -un)"
# Docker is preinstalled on GitHub's Ubuntu image. Its FORWARD policy can
# prevent Incus guest egress; allow only traffic from the managed bridge and
# established reply traffic. This modifies the disposable runner only.
bridge="$(sudo incus network list --format csv | awk -F, '$2=="bridge" && $3=="YES" {print $1}')"
[[ "$bridge" =~ ^[a-zA-Z0-9_.-]+$ ]]
if sudo iptables -S DOCKER-USER >/dev/null 2>&1; then
  sudo iptables -I DOCKER-USER -i "$bridge" -j ACCEPT
  sudo iptables -I DOCKER-USER -o "$bridge" -m conntrack --ctstate RELATED,ESTABLISHED -j ACCEPT
fi
sg incus-admin -c 'incus version && incus storage list && incus network list && incus list'
