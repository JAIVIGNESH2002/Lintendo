#!/usr/bin/env bash
# Mock scenario verification, including rejection of accidental replacement.
set -euo pipefail
cd "$(dirname "$0")/.."
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
export MOCK_CONSTRAINT_ROOT="$PWD" MOCK_CONSTRAINT_LOG="$tmp/calls"
export PATH="$tmp:$PATH"
cat > "$tmp/incus" <<'MOCK'
#!/usr/bin/env bash
set -euo pipefail
[ "$1" = exec ] && [ "$2" = local:lintendo-mock ] && [ "$3" = -- ]
shift 3
printf '%s\n' "$*" >> "$MOCK_CONSTRAINT_LOG"
db_id="$(printf 'a%.0s' {1..64})"
image_id="sha256:$(printf 'b%.0s' {1..64})"
replacement="sha256:$(printf 'c%.0s' {1..64})"
case "$*" in
  'cat /var/lib/blackmesa/quest-evidence/postgres-id') echo "$db_id" ;;
  'cat /var/lib/blackmesa/quest-evidence/payments-image'|'cat /var/lib/blackmesa/quest-evidence/report-image') echo "$image_id" ;;
  'cat /var/lib/blackmesa/quest-evidence/original-payment') echo '1700000000.000000' ;;
  "docker inspect -f {{.Id}} postgres")
    if [ "${CASE:-ok}" = db-replaced ]; then printf 'd%.0s' {1..64}; echo; else echo "$db_id"; fi ;;
  "docker inspect -f {{.Image}} payments-api"|"docker inspect -f {{.Image}} report-worker")
    if [ "${CASE:-ok}" = image-replaced ]; then echo "$replacement"; else echo "$image_id"; fi ;;
  'docker exec payments-api sha256sum /opt/payments-api/app.py')
    if [ "${CASE:-ok}" = code-changed ]; then echo 'bad  app.py'; else sha256sum "$MOCK_CONSTRAINT_ROOT/scenarios/docker/unreachable-database/assets/status-server.py"; fi ;;
  'docker inspect -f {{.AppArmorProfile}} postgres') echo lintendo-postgres ;;
  'docker exec postgres cat /proc/self/attr/current')
    if [ "${CASE:-ok}" = not-confined ]; then echo unconfined; else echo 'lintendo-postgres (enforce)'; fi ;;
  *'SELECT extract(epoch FROM processed_at)'*)
    if [ "${CASE:-ok}" = payment-lost ]; then echo ''; else echo '1700000000.000000'; fi ;;
  'docker inspect -f {{.State.Running}} payments-api') echo true ;;
  'docker exec payments-api python3 /opt/payments-api/app.py charge '*) echo "charged:${*: -1}" ;;
  'docker inspect -f '*'.Mounts'*' report-worker') echo /var/lib/blackmesa/reports:true ;;
  'grep -Fxq archived-report:2026 /var/lib/blackmesa/reports/archive.txt') [ "${CASE:-ok}" != archive-lost ] ;;
  *) exit 0 ;;
esac
MOCK
chmod +x "$tmp/incus"
db=scenarios/docker/unreachable-database/host/verify.sh
reports=scenarios/docker/read-only-reports/host/verify.sh
for script in "$db" "$reports"; do
  CASE=ok bash "$script" local:lintendo-mock >/dev/null
done
for mode in db-replaced image-replaced code-changed not-confined payment-lost; do
  : > "$MOCK_CONSTRAINT_LOG"
  if CASE="$mode" bash "$db" local:lintendo-mock >/dev/null 2>&1; then
    echo "Database accepted invalid constraint: $mode" >&2; exit 1
  fi
  if grep -q 'app.py charge' "$MOCK_CONSTRAINT_LOG"; then
    echo "Database probed despite invalid constraint: $mode" >&2; exit 1
  fi
done
for mode in image-replaced archive-lost; do
  if CASE="$mode" bash "$reports" local:lintendo-mock >/dev/null 2>&1; then
    echo "Reports accepted invalid constraint: $mode" >&2; exit 1
  fi
done
echo 'Constraint tests passed.'
