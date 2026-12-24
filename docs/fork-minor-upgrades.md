# Minor PostgreSQL releases in this fork

Scope: standard `postgres-flex` (repmgr), Linux/amd64, PostgreSQL 15, 16, 17 and 18.
Do not use these images for TimescaleDB, a different major version, a different architecture, or a differently managed cluster.
TimescaleDB is maintained and published independently; see [the TimescaleDB runbook](fork-timescaledb.md).

## Build and publish

- The target minor is the default `ARG PG_VERSION` in each `pgNN/Dockerfile`. No second workflow version list is needed.
- The weekly "Check PostgreSQL minor releases" workflow compares these with stable numeric release tags from the upstream PostgreSQL GitHub mirror. It fails on differences, without changing code or publishing anything. A tag can precede availability in the package repositories: wait until the image builds successfully.
- Review the official release notes and update only the appropriate `PG_VERSION` values via a PR. PostgreSQL 15 uses the explicit Bookworm image; 16–18 retain Fly's Ubuntu Noble/PGDG install approach. The final Dockerfile check rejects a server/client version mismatch even if apt selected a different version.
- PR builds and manual runs with publish=false build each standard image and smoke-test its version, metadata, packaged commands, fresh database initialization, PostGIS/repmgr extensions, writes and restart. This is not a Fly HA integration test.
- After merge, manually run "Build and publish fork images" on master with publish=true. Each major's build must pass its own tests before pushing. If one fails, others may publish independently. The scope is deliberately limited to linux/amd64.
- Images go to `ghcr.io/rubenfer/postgres-flex:<major>.<minor>` and to a unique run/attempt tag. GitHub Packages may initially be private even for a public repository: in the package settings configure public visibility if you want Fly to pull anonymously, or configure supported registry authentication. No Docker Hub or Fly credentials are required by the workflow.
- Copy the digest from the workflow summary and deploy that immutable reference. The plain version tag is mutable if rebuilt. There is no `latest` or major-only tag to prevent unintended upgrades. Rebuilding is not bit-for-bit reproducible while dependencies and base image tags can change. In particular the existing repmgr package pins and HAProxy sources may need maintenance if they are no longer available.
- All four standard images use repmgr 5.5.1 from the signed PGDG repository (Debian 12 for PG15, Ubuntu 24.04 for PG16–18). The active repositories did not yet provide upstream 5.5.2 on 2026-12-24. Review and update this pin when compatible packages are available; in particular, review upstream security fixes. Before using a new image on an existing cluster, inspect installed versus available repmgr and PostGIS extension versions and follow their documented upgrade procedures (do not automatically alter extensions during startup). Mixed repmgr versions and extension upgrades require a topology-specific plan.
- HAProxy uses the current packaged 3.2 branch for Debian 12 and 3.3 for Ubuntu 24.04; newer upstream branches had no packages in these repositories on 2026-12-24. Barman and PostGIS are selected from PGDG at build time, rather than frozen to a distribution release's original versions.
- Standard images use the maintained Prometheus community postgres_exporter v0.21.1. The native database collector replaces the old custom size query; the smoke test verifies the metric. Check your actual dashboards/alerts for any other changed metric names and labels before rolling out. This exporter still supports auto-discovery; future versions may require migrating deprecated options. TimescaleDB has its own build and smoke-test workflow.


## Initial target versions

| PostgreSQL major | Minor target |
| --- | --- |
| 15 | 15.20 |
| 16 | 16.16 |
| 17 | 17.12 |
| 18 | 18.7 |

Verify against https://www.postgresql.org/support/versioning/ and the release notes for all skipped minor releases (including post-update SQL, reindex instructions and extension compatibility). A minor upgrade normally does not require pg_upgrade, but it does require restart.

## Before updating an existing Fly app

1. Inventory all Machines, current image/digest, architecture, PGDATA volume, primary/replica roles, PostgreSQL server major and explicitly installed extensions. Confirm source is standard postgres-flex with repmgr rather than TimescaleDB or other tooling.
2. Save Machine configuration and the original image/digest. Make a verified backup (including roles/globals and databases); verify restore in an isolated app/cluster. Retain the old image and recovery volume/backup. A volume snapshot alone is not a substitute for a tested restore.
3. Test the exact fork digest against a restored copy in a separate Fly app, checking startup, writable primary, replication if applicable, all extensions, TLS, backups and app queries. The source Fly image may be much older than this fork; changes to underlying OS, repmgr, HAProxy, libc/ICU/collations, PostGIS and Fly's Go components can matter even when the PostgreSQL major matches. Do not ignore collation version warnings; follow the documented reindex/refresh process.
4. Schedule a maintenance window, particularly for a single-Machine database, and stop writes when appropriate. For HA clusters, establish a topology-specific plan: update and verify replicas before any controlled switchover and primary update; check replication and health after each operation. Never update every Machine simultaneously.

Read-only inventory:
```sh
fly image show -a APP
fly machine list -a APP
fly machine status MACHINE_ID -a APP
```

For a verified single-Machine standard PostgreSQL app on the matching major, replace APP, MACHINE_ID and DIGEST with actual values:
```sh
fly machine update MACHINE_ID -a APP --image ghcr.io/rubenfer/postgres-flex@sha256:DIGEST
fly machine status MACHINE_ID -a APP
fly checks list -a APP
fly logs -a APP
```

The update changes the image of the existing Machine; inspect the configuration diff before confirming and preserve mounts/environment. Do not run `fly image update` as a custom-fork release mechanism. Connect to the server and verify `SELECT version();`, writable queries and extensions; confirm backups and replication where relevant. Inspect logs for storage, permissions, collation, recovery and health check errors.

If a problem occurs, stop writes and assess recovery before changing the image back. Reverting the old image digest is not a guaranteed data rollback: minor release fixes, extension updates, and other changes may have changed database state. Restore the verified backup into an isolated recovery app when needed and reconcile any writes since backup. Never replace or delete the original production volume to troubleshoot.

References:
- https://www.postgresql.org/support/versioning/
- https://www.postgresql.org/docs/release/
- https://fly.io/docs/flyctl/machine-update/
- https://docs.github.com/en/packages/working-with-a-github-packages-registry/working-with-the-container-registry
