#!/usr/bin/env bash
set -euo pipefail

install -d -m 0755 /opt/blackmesa/payments-api
install -m 0644 /opt/blackmesa/status-server.py /opt/blackmesa/payments-api/status-server.py
install -m 0644 /opt/blackmesa/payments-api.Dockerfile /opt/blackmesa/payments-api/Dockerfile
rm -f /opt/blackmesa/status-server.py /opt/blackmesa/payments-api.Dockerfile /opt/blackmesa/blackmesa.service

systemctl enable --now docker

for _ in $(seq 1 30); do
  if docker info >/dev/null 2>&1; then
    break
  fi
  sleep 1
done

docker info >/dev/null 2>&1

# Debian 13's Docker 26 default profile lacks an explicit policy ABI. Load
# the corresponding rules with an explicit ABI only inside this guest,
# preserving outer Incus confinement and Docker's default deny rules.
if ! docker info --format '{{json .SecurityOptions}}' | grep -Fq name=apparmor; then
  echo 'PostgreSQL quest requires AppArmor support; no unconfined fallback' >&2
  exit 1
fi
apparmor_parser -Kr /opt/blackmesa/postgres.apparmor

docker rm -f payments-api postgres >/dev/null 2>&1 || true
docker network rm blackmesa-isolated blackmesa-payments >/dev/null 2>&1 || true

docker network create blackmesa-payments >/dev/null
docker volume create blackmesa-postgres-data >/dev/null

docker run -d \
  --name postgres \
  --security-opt apparmor=lintendo-postgres \
  --network blackmesa-payments \
  --network-alias postgres \
  -e POSTGRES_USER=blackmesa \
  -e POSTGRES_PASSWORD=blackmesa \
  -e POSTGRES_DB=payments \
  -v blackmesa-postgres-data:/var/lib/postgresql/data \
  postgres:16-alpine >/dev/null

for _ in $(seq 1 60); do
  if docker exec postgres pg_isready -h 127.0.0.1 -U blackmesa -d payments >/dev/null 2>&1; then
    break
  fi
  # A stopped container will not become ready; surface the actual failure.
  if [ "$(docker inspect -f '{{.State.Running}}' postgres)" != true ]; then
    break
  fi
  sleep 1
done
if ! docker exec postgres pg_isready -h 127.0.0.1 -U blackmesa -d payments >/dev/null 2>&1; then
  printf 'PostgreSQL failed to become ready\n' >&2
  docker ps -a >&2 || true
  docker logs --tail 60 postgres >&2 || true
  exit 1
fi

# Check that the actual process is confined, not merely the Docker setting.
[ "$(docker inspect -f '{{.AppArmorProfile}}' postgres)" = lintendo-postgres ]
docker exec postgres cat /proc/self/attr/current | grep -Eq '(^|//&)lintendo-postgres \(enforce\)$'

docker build -t blackmesa/payments-api:local /opt/blackmesa/payments-api >/dev/null

docker run -d \
  --name payments-api \
  --network blackmesa-payments \
  -e DB_HOST=postgres \
  -e DB_NAME=payments \
  -e DB_USER=blackmesa \
  -e DB_PASSWORD=blackmesa \
  blackmesa/payments-api:local >/dev/null

for _ in $(seq 1 30); do
  if docker exec payments-api python3 /opt/payments-api/app.py charge setup-probe >/dev/null 2>&1; then
    break
  fi
  sleep 1
done

if ! docker exec payments-api python3 /opt/payments-api/app.py charge setup-probe >/dev/null 2>&1; then
  printf 'payments-api setup probe failed\n' >&2
  docker ps -a >&2 || true
  docker logs payments-api >&2 || true
  docker logs postgres >&2 || true
  exit 1
fi
docker exec postgres psql -U blackmesa -d payments -c "DELETE FROM payments WHERE token = 'setup-probe';" >/dev/null

# Scenario-owned recovery evidence. The learner is trusted guest root; this
# catches accidental recreation/replacement, not deliberate evidence forgery.
install -d -m 0700 /var/lib/blackmesa/quest-evidence
docker inspect -f '{{.Id}}' postgres > /var/lib/blackmesa/quest-evidence/postgres-id
docker inspect -f '{{.Image}}' payments-api > /var/lib/blackmesa/quest-evidence/payments-image
docker exec payments-api python3 /opt/payments-api/app.py charge original-payment >/dev/null
docker exec postgres psql -U blackmesa -d payments -v ON_ERROR_STOP=1 -Atq -c   "SELECT extract(epoch FROM processed_at) FROM payments WHERE token = 'original-payment';"   > /var/lib/blackmesa/quest-evidence/original-payment
[ -s /var/lib/blackmesa/quest-evidence/original-payment ]
