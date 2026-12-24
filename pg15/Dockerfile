ARG PG_VERSION=15.20
ARG PG_MAJOR_VERSION=15
ARG VERSION=custom

FROM golang:1.27.5

WORKDIR /go/src/github.com/fly-apps/fly-postgres
COPY . .

RUN CGO_ENABLED=0 GOOS=linux go build -v -o /fly/bin/event_handler ./cmd/event_handler
RUN CGO_ENABLED=0 GOOS=linux go build -v -o /fly/bin/failover_validation ./cmd/failover_validation
RUN CGO_ENABLED=0 GOOS=linux go build -v -o /fly/bin/pg_unregister ./cmd/pg_unregister
RUN CGO_ENABLED=0 GOOS=linux go build -v -o /fly/bin/start_monitor ./cmd/monitor
RUN CGO_ENABLED=0 GOOS=linux go build -v -o /fly/bin/start_admin_server ./cmd/admin_server
RUN CGO_ENABLED=0 GOOS=linux go build -v -o /fly/bin/flexctl ./cmd/flexctl

RUN CGO_ENABLED=0 GOOS=linux go build -v -o /fly/bin/start ./cmd/start

COPY ./bin/* /fly/bin/

FROM quay.io/prometheuscommunity/postgres-exporter:v0.21.1 AS postgres_exporter
FROM postgres:${PG_VERSION}-bookworm
ENV FLY_POSTGRES_EXPORTER_BUILTIN_DATABASE=1
ENV PGDATA=/data/postgresql
ENV PGPASSFILE=/data/.pgpass
ENV AWS_SHARED_CREDENTIALS_FILE=/data/.aws/credentials

ARG VERSION
ARG PG_MAJOR_VERSION
ARG PG_VERSION
ARG POSTGIS_MAJOR=3
ARG HAPROXY_VERSION=3.2
ARG REPMGR_VERSION=5.5.1

LABEL fly.app_role=postgres_cluster
LABEL fly.version=${VERSION}
LABEL fly.pg-version=${PG_VERSION}
LABEL fly.pg-manager=repmgr

RUN apt-get update && apt-get install --no-install-recommends -y \
    ca-certificates iproute2 curl bash dnsutils vim socat procps ssh gnupg rsync barman-cli barman barman-cli-cloud cron \
    && apt autoremove -y

# Repmgr from the signed PGDG repository already configured by the base image.
RUN apt-get update && \
    repmgr_package="postgresql-${PG_MAJOR_VERSION}-repmgr" && \
    repmgr_candidate="$(LC_ALL=C apt-cache policy "$repmgr_package" | awk '/Candidate:/ {print $2}')" && \
    case "$repmgr_candidate" in \
        "$REPMGR_VERSION"-*.pgdg12+*) ;; \
        *) echo "Unexpected repmgr candidate: $repmgr_candidate (expected $REPMGR_VERSION for Debian 12)" >&2; exit 1 ;; \
    esac && \
    apt-get install --no-install-recommends -y "$repmgr_package=$repmgr_candidate"

# PostGIS
RUN apt-get update && apt-get install --no-install-recommends -y \
    postgresql-$PG_MAJOR-postgis-$POSTGIS_MAJOR \
    postgresql-$PG_MAJOR-postgis-$POSTGIS_MAJOR-scripts

# Haproxy
RUN curl https://haproxy.debian.net/bernat.debian.org.gpg \
    | gpg --dearmor > /usr/share/keyrings/haproxy.debian.net.gpg

RUN echo deb "[signed-by=/usr/share/keyrings/haproxy.debian.net.gpg]" \
    https://haproxy.debian.net bookworm-backports-${HAPROXY_VERSION} main \
    > /etc/apt/sources.list.d/haproxy.list

RUN apt-get update && apt-get install --no-install-recommends -y \
    haproxy=$HAPROXY_VERSION.\* \
    && apt autoremove -y

COPY --from=0 /fly/bin/* /usr/local/bin
COPY --from=postgres_exporter /bin/postgres_exporter /usr/local/bin/

ADD /config/* /fly/
RUN mkdir -p /run/haproxy/
RUN usermod -d /data postgres

# A build must never advertise a PostgreSQL version different from its binaries.
RUN test "$(postgres --version | awk '{print $3}')" = "$PG_VERSION" && \
    test "$(psql --version | awk '{print $3}')" = "$PG_VERSION"

EXPOSE 5432

CMD ["start"]
