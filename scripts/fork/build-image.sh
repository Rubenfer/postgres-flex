#!/usr/bin/env bash
# Build and smoke-test one explicit major/minor. No registry writes here.
set -euo pipefail

major="${1:?Usage: build-image.sh MAJOR IMAGE}"
image="${2:?Usage: build-image.sh MAJOR IMAGE}"
case "$major" in 15|16|17|18) ;; *) echo "Unsupported major: $major" >&2; exit 1 ;; esac
version="$(sed -n 's/^ARG PG_VERSION=//p' "pg$major/Dockerfile")"
[[ "$version" =~ ^${major}\.[0-9]+$ ]]
release="${FORK_RELEASE:-custom}"
docker build --pull --no-cache --platform linux/amd64 \
  --build-arg "PG_VERSION=$version" --build-arg "PG_MAJOR_VERSION=$major" \
  --build-arg "VERSION=$release" \
  --label "org.opencontainers.image.source=https://github.com/Rubenfer/postgres-flex" \
  --label "org.opencontainers.image.revision=$(git rev-parse HEAD)" \
  -f "pg$major/Dockerfile" -t "$image" .
test "$(docker inspect --format '{{ index .Config.Labels "fly.pg-version" }}' "$image")" = "$version"
test "$(docker inspect --format '{{ index .Config.Labels "fly.app_role" }}' "$image")" = postgres_cluster
test "$(docker inspect --format '{{ index .Config.Labels "fly.pg-manager" }}' "$image")" = repmgr

# Test PostgreSQL and bundled extensions against a throwaway data directory,
# without Fly credentials, networking, or a production volume.
docker run --rm -i --network none --entrypoint bash "$image" -s -- "$version" <<'SMOKE'
set -euo pipefail
version="$1"
test "$PGDATA" = /data/postgresql
test "$(postgres --version | awk '{print $3}')" = "$version"
test "$(psql --version | awk '{print $3}')" = "$version"
for bin in start flexctl start_monitor start_admin_server haproxy postgres_exporter repmgr; do
  command -v "$bin"
done
haproxy -v
repmgr --version
postgres_exporter --version
barman --version
barman-cloud-backup --version
barman-cloud-wal-archive --version
barman-cloud-restore --version
# Validate HAProxy's existing Fly config without starting it or using Fly DNS.
PRIMARY_REGION=test FLY_APP_NAME=smoke PG_LISTEN_ADDRESS=::1 haproxy -c -f /fly/haproxy.cfg
dpkg-query -W "postgresql-${version%%.*}-repmgr" "postgresql-${version%%.*}-postgis-3" haproxy barman barman-cli-cloud
tmp="$(mktemp -d)"
chown postgres:postgres "$tmp"
exporter_pid=""
cleanup() {
  if [[ -n "$exporter_pid" ]]; then
    kill "$exporter_pid" 2>/dev/null || true
    wait "$exporter_pid" 2>/dev/null || true
  fi
  runuser -u postgres -- pg_ctl -D "$tmp/data" -m fast -w stop >/dev/null 2>&1 || true
  rm -rf "$tmp"
}
trap cleanup EXIT
runuser -u postgres -- initdb -D "$tmp/data" --locale=en_US.utf8 --auth=trust
runuser -u postgres -- pg_ctl -D "$tmp/data" -o "-k $tmp -c listen_addresses=127.0.0.1" -w start
runuser -u postgres -- psql -h "$tmp" -d postgres -v ON_ERROR_STOP=1 \
  -c 'CREATE EXTENSION postgis;' \
  -c 'CREATE EXTENSION repmgr;' \
  -c 'CREATE TABLE smoke (id integer PRIMARY KEY); INSERT INTO smoke VALUES (1);'
test "$(runuser -u postgres -- psql -h "$tmp" -d postgres -Atc 'SELECT id FROM smoke;')" = 1
# Exercise the new exporter against the isolated database and confirm the legacy
# database-size metric is present exactly once with the expected label.
DATA_SOURCE_URI=127.0.0.1:5432/postgres?sslmode=disable DATA_SOURCE_USER=postgres DATA_SOURCE_PASS="" \
  postgres_exporter --web.listen-address=127.0.0.1:9187 --log.level=warn \
    --auto-discover-databases --exclude-databases=template0,template1 >"$tmp/exporter.log" 2>&1 &
exporter_pid=$!
for attempt in {1..30}; do
  if curl --fail --silent --max-time 5 http://127.0.0.1:9187/metrics >"$tmp/metrics"; then
    break
  fi
  sleep 1
done
if ! grep -Eq '^pg_up(\{[^}]*\})? 1$' "$tmp/metrics" || \
   [[ "$(grep -c '^pg_database_size_bytes{.*datname="postgres"' "$tmp/metrics")" != 1 ]]; then
  cat "$tmp/exporter.log" >&2
  exit 1
fi
kill "$exporter_pid"
wait "$exporter_pid" || true
exporter_pid=""
runuser -u postgres -- pg_ctl -D "$tmp/data" -m fast -w stop
runuser -u postgres -- pg_ctl -D "$tmp/data" -o "-k $tmp -c listen_addresses=127.0.0.1" -w start
test "$(runuser -u postgres -- psql -h "$tmp" -d postgres -Atc 'SELECT id FROM smoke;')" = 1
SMOKE
