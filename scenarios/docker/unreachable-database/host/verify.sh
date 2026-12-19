#!/usr/bin/env bash
set -euo pipefail

instance="${1:?instance name required}"
scenario_dir="${LINTENDO_SCENARIO_DIR:-$(cd "$(dirname "$0")/.." && pwd)}"
evidence=/var/lib/blackmesa/quest-evidence
fail() { printf 'Verification failed: %s\n' "$*" >&2; exit 1; }

# An identically named replacement DB or retagged application is not enough.
expected_db="$(incus exec "$instance" -- cat "$evidence/postgres-id")"
actual_db="$(incus exec "$instance" -- docker inspect -f '{{.Id}}' postgres)"
[[ "$expected_db" =~ ^[a-f0-9]{64}$ ]] && [ "$actual_db" = "$expected_db" ] ||
  fail 'original PostgreSQL container was replaced'
expected_image="$(incus exec "$instance" -- cat "$evidence/payments-image")"
actual_image="$(incus exec "$instance" -- docker inspect -f '{{.Image}}' payments-api)"
[[ "$expected_image" =~ ^sha256:[a-f0-9]{64}$ ]] && [ "$actual_image" = "$expected_image" ] ||
  fail 'original payments API image was replaced'
expected_code="$(sha256sum "$scenario_dir/assets/status-server.py" | awk '{print $1}')"
actual_code="$(incus exec "$instance" -- docker exec payments-api sha256sum /opt/payments-api/app.py | awk '{print $1}')"
[ "$actual_code" = "$expected_code" ] || fail 'supplied application code was changed'
[ "$(incus exec "$instance" -- docker inspect -f '{{.AppArmorProfile}}' postgres)" = lintendo-postgres ] ||
  fail 'PostgreSQL AppArmor profile was changed'
incus exec "$instance" -- docker exec postgres cat /proc/self/attr/current |
  grep -Eq '(^|//&)lintendo-postgres \(enforce\)$' || fail 'PostgreSQL is not confined'
expected_payment="$(incus exec "$instance" -- cat "$evidence/original-payment")"
actual_payment="$(incus exec "$instance" -- docker exec postgres psql -U blackmesa -d payments -v ON_ERROR_STOP=1 -Atq -c   "SELECT extract(epoch FROM processed_at) FROM payments WHERE token = 'original-payment';")"
[ -n "$expected_payment" ] && [ "$actual_payment" = "$expected_payment" ] ||
  fail 'original payment history was lost or changed'

incus exec "$instance" -- docker exec postgres pg_isready -U blackmesa -d payments >/dev/null
incus exec "$instance" -- docker volume inspect blackmesa-postgres-data >/dev/null
incus exec "$instance" -- docker exec postgres psql -U blackmesa -d payments -c "SELECT 1;" >/dev/null
incus exec "$instance" -- test "$(incus exec "$instance" -- docker inspect -f '{{.State.Running}}' payments-api)" = "true"

token="verify$(date +%s%N)$$"
cleanup() {
  incus exec "$instance" -- docker exec postgres psql -U blackmesa -d payments -c "DELETE FROM payments WHERE token = '$token';" >/dev/null 2>&1 || true
}
trap cleanup EXIT

result="$(incus exec "$instance" -- docker exec payments-api python3 /opt/payments-api/app.py charge "$token")"
[ "$result" = "charged:$token" ]

printf '✓ PostgreSQL remains healthy\n'
printf '✓ Original database and payment record preserved\n'
printf '✓ Supplied application image and code preserved\n'
printf '✓ PostgreSQL AppArmor confinement retained\n'
printf '✓ payments API is operational\n'
printf '✓ API can communicate with PostgreSQL\n'
printf '✓ fresh database-backed operation succeeds\n'

