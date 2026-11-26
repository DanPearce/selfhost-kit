# Upgrade and roll back safely

Treat application code, container images and database storage as separate changes. Schedule downtime where a migration or reboot may interrupt service. Record what is running and verify an encrypted backup before changing state.

## Apply app and image updates

Start from a clean, reviewed app revision. Rebuild or pull the updated image in a test setup and check the site, health endpoint and any background jobs. Keep the current working image available until the new one has passed its checks. The example [SSH deploy](guides/11-auto-deploy.md) retains the previous image, checks the running image ID and can restore it locally.

Record the Compose state from the app directory on the server:

```bash
cd /srv/django-notes &&
sudo docker compose ps &&
sudo docker compose images &&
sudo docker compose exec -T db psql -U notes -d notes -Atc 'show server_version'
```

Expect a healthy database and a running web container. Keep the revisions and image IDs in your private change note. When a minor PostgreSQL update is available within the selected major release, review its release notes, rehearse the update with a recent dump, and allow for a database restart.

## Rehearse a PostgreSQL major upgrade

The kit’s lab moves a sample using a logical dump from PostgreSQL 17 into a separate PostgreSQL 18 container. It verifies that the same row exists in both databases. Run locally:

```bash
bash scripts/tests/postgres-upgrade.test.sh
```

Expect `PostgreSQL upgrade drill passed`. It creates disposable volumes and a database password at run time. The official guide covers compatibility, extension checks and alternatives for larger databases. [PostgreSQL’s upgrading guide](https://www.postgresql.org/docs/18/upgrading.html)

For a real upgrade:

1. Check application support for the target PostgreSQL version. Inventory roles, grants, extensions, database settings and any data beyond the example’s single database.
2. Start the new major release using a fresh volume and its documented mount path. Retain the old container configuration and volume for recovery.
3. Rehearse the restore and verify permissions, schema, extensions and representative records. Measure how long the restore and application verification take.
4. During the change window, pause writes, take the final dump and store it encrypted. Restore it into the new database. Point the app at the new database and run its checks before reopening writes.
5. If a check fails before writes resume, switch the app back to the old database. Once the new database accepts writes, plan how to preserve those changes before any switch back. Keep a verified recovery copy after the upgrade.

An application image rollback leaves database changes in place. Use [the recovery guide](recovery.md) when the older app needs an earlier schema or data state.
