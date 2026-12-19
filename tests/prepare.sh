#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
export PREP_LOG="$tmp/sudo.log" PREP_BIN="$tmp/bin"
mkdir "$PREP_BIN"
for cmd in bash grep cut; do ln -s "$(command -v "$cmd")" "$PREP_BIN/$cmd"; done
cat > "$PREP_BIN/uname" <<'MOCK'
#!/bin/bash
if [ "$1" = "-s" ]; then echo Linux; else echo x86_64; fi
MOCK
cat > "$PREP_BIN/awk" <<'MOCK'
#!/bin/bash
if [[ "$*" == *VERSION_ID* ]]; then echo "${MOCK_VERSION:-13}"
elif [[ "$*" == *'found=1'* ]]; then
  while read -r line; do
    [[ "$line" == *,YES,* ]] && exit 0
  done
  exit 1
else echo debian; fi
MOCK
cat > "$PREP_BIN/id" <<'MOCK'
#!/bin/bash
case "$1" in -un) echo learner;; -u) echo 1000;; -nG) echo learner;; esac
MOCK
cat > "$PREP_BIN/sudo" <<'MOCK'
#!/bin/bash
echo "$*" >> "$PREP_LOG"
case "$*" in
  *'profile list'*) echo 'default,,0';;
  *'profile show default'*) printf '%s\n' 'config: {}' 'devices: {}';;
  *'network list'*) if [ "${MOCK_NETWORK:-0}" = 1 ]; then echo 'custom,bridge,YES,10.1.0.1/24'; fi;;
  *'storage list'*) if [ "${MOCK_EXISTING:-0}" = 1 ]; then echo existing; fi;;
esac
exit 0
MOCK
for cmd in wget flock incus; do
  printf '#!/bin/bash\nexit 0\n' > "$PREP_BIN/$cmd"
done
chmod +x "$PREP_BIN"/{uname,awk,id,sudo,wget,flock,incus}
# Note: awk, id, sudo and uname are mocked; no real host changes occur.
run_prepare() {
  PATH="$PREP_BIN" /bin/bash -c 'set -euo pipefail; . runtime/lib/scenario.sh; . runtime/lib/prepare.sh; lintendo_prepare "$1"' shell "$1"
}
run_prepare 0 | grep 'No changes made'
[ ! -e "$PREP_LOG" ]
run_prepare 1 >/dev/null
grep -Fxq 'usermod -aG incus-admin learner' "$PREP_LOG"
if grep -q 'admin init' "$PREP_LOG"; then exit 1; fi
rm "$PREP_BIN/incus" "$PREP_LOG"
run_prepare 1 >/dev/null
grep -Fxq 'apt-get install -y incus' "$PREP_LOG"
grep -Fxq 'incus --force-local admin init --auto --storage-backend=dir' "$PREP_LOG"
: > "$PREP_LOG"
export MOCK_EXISTING=1
run_prepare 1 >/dev/null
if grep -q 'admin init' "$PREP_LOG"; then exit 1; fi
: > "$PREP_LOG"
unset MOCK_EXISTING
export MOCK_NETWORK=1
run_prepare 1 >/dev/null
if grep -q 'admin init' "$PREP_LOG"; then exit 1; fi
: > "$PREP_LOG"
export MOCK_VERSION=12
if run_prepare 1; then exit 1; fi
[ ! -s "$PREP_LOG" ]
echo 'Preparation tests passed.'
