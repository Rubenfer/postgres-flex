# TimescaleDB images in this fork

Scope: existing Fly unmanaged PostgreSQL clusters using repmgr and TimescaleDB, Linux/amd64. All four variants use Ubuntu 24.04 (Noble) and the signed PGDG and TimescaleDB Noble APT repositories. Standard postgres-flex images and their publication workflow remain independent.

## Reviewed compatibility matrix (2026-12-24)

| PostgreSQL | TimescaleDB | Toolkit | Exact TimescaleDB and loader package |
| --- | --- | --- | --- |
| 15.20 | 2.28.5 | 1.27.0 | 2.28.5~ubuntu24.04-1520 |
| 16.16 | 2.32.3 | 1.30.0 | 2.32.3~ubuntu24.04-1616 |
| 17.12 | 2.32.3 | 1.30.0 | 2.32.3~ubuntu24.04-1712 |
| 18.7 | 2.32.3 | 1.30.0 | 2.32.3~ubuntu24.04-1807 |

The matrix uses the highest packaged versions for each major in the Noble amd64 package index, including matching PostgreSQL-minor builds for the extension and the loader. TimescaleDB 2.29 removed PostgreSQL 15 support; 2.28.5 is the latest compatible package in that repository, not a claim that the older branch receives all security fixes. The toolkit packages are also selected independently by major from that index and are tested by creating the extension. PostgreSQL 15 is a legacy compatibility option; plan a PostgreSQL major upgrade rather than relying indefinitely on these older branches.

The 2.32.1 release fixes a scheduler incompatibility with PostgreSQL 16.16/17.12/18.7; do not pair these PostgreSQL minors with an older incompatible TimescaleDB binary. Review vendor release notes for each change.

## Build and publish

- The version defaults in each `pgNN/Dockerfile-timescaledb` are the source of truth. For a new PostgreSQL minor or TimescaleDB version, review Packagecloud Noble package metadata for the exact major/minor, update the PostgreSQL, TimescaleDB, loader and toolkit pins together as necessary, and run all checks. A PostgreSQL release tag alone does not establish extension ABI compatibility.
- The independent **Build and publish TimescaleDB images** workflow compiles all four variants on pull requests, using `scripts/fork/build-timescaledb-image.sh`. A manual invocation with publish=false runs the same tests.
- The smoke tests verify the OS, PostgreSQL and SQL extension versions, preload configuration, toolkit, hypertable queries, scheduler background jobs, persistence across restart, HAProxy, repmgr, Barman and metric scraping. They use a temporary isolated database, not a production volume or Fly cluster.
- After merge, manually run the TimescaleDB workflow on master with publish=true. Each tested variant is published to `ghcr.io/rubenfer/postgres-flex-timescaledb` with a PostgreSQL minor tag (e.g. `16.16`), a combined tag (e.g. `16.16-ts2.32.3`) and a unique run/attempt tag. The first two tags can move; use the workflow's immutable digest for deployment.
- No workflow deploys to Fly. GHCR may require configuring the newly created package as public or arranging supported registry authentication before Fly can pull it. No standard image publication is triggered by this workflow.

## Existing clusters and new databases

TimescaleDB uses the same Fly start binary, with `TIMESCALEDB_ENABLED=true` enabling the library in shared_preload_libraries. The package makes the extension available; create it in each new database that needs it with `CREATE EXTENSION timescaledb;` (and `CREATE EXTENSION timescaledb_toolkit;` if needed). No automatic SQL extension upgrade is performed.

Follow [the standard upgrade precautions](fork-minor-upgrades.md) for backups, restore validation, volume preservation and health checks, plus these TimescaleDB-specific requirements:

- Do not use a standard image for an existing TimescaleDB database or change PostgreSQL major in place with a container update.
- Inventory extension versions in **every database**, including toolkit, PostGIS and repmgr. Review supported upgrade paths, including any intermediate TimescaleDB/PG versions and whether older shared libraries and SQL upgrade scripts are available.
- Follow the upstream TimescaleDB upgrade procedure on an isolated restored copy first. An update may require restarting/loading the new loader and using a fresh `psql -X` session for `ALTER EXTENSION timescaledb UPDATE`; do not assume changing the image updates the catalog. Perform extension upgrades and cluster rollouts in the vendor-prescribed sequence, and verify replication, background jobs, hypertables, compression/columnstore, continuous aggregates, application queries and backups.
- PG15 changes from the upstream Debian-based container to Ubuntu Noble; inspect libc/ICU collation version mismatches on restored data and follow PostgreSQL guidance on reindexing/refreshing collation versions. Do not ignore them. Test the exact digest on a restored copy before touching production.
- Keep the original digest and verified recoverable backup; an image rollback cannot undo SQL extension upgrades.

References:
- https://github.com/timescale/timescaledb/releases/tag/2.29.0
- https://github.com/timescale/timescaledb/releases/tag/2.32.1
- https://github.com/timescale/timescaledb/releases/tag/2.32.3
- https://packagecloud.io/timescale/timescaledb
- https://github.com/timescale/timescaledb-toolkit/releases
