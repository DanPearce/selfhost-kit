# Recover from the loss of a VPS

The ordinary [restore drill](guides/03-backups.md) tests a dump on a running server. This drill starts with a blank server. Rehearse it with sample data on a disposable host before you need it.

## Keep a recovery kit off the server

| Keep somewhere you can reach from a new host | Why |
| --- | --- |
| Backup storage location, read access, and the rclone crypt password and salt | Download and decrypt the backup |
| App repositories, known-good revisions, Compose files and customised proxy configuration | Rebuild and route the apps |
| App configuration and any keys needed to decrypt application data, stored in a password manager or secret store | Recover data and reconnect external services |
| SSH console access and DNS access | Set up a new admin key and switch traffic |
| Last successful backup timestamp and a way to check expected records | Decide which backup to restore and verify it |

The example backup includes selected server configuration and files written by installed backup hooks. Inspect the backup and keep app uploads or other data with their own hooks. TLS private keys, app environment files and the rclone configuration are kept separately. Plan to reissue certificates or restore them through your certificate provider.

## Rehearse locally

From the checkout on a machine with Docker:

```bash
bash scripts/lab.sh recovery-drill
```

Expect `Recovery drill passed`. The lab dumps a sample note into an encrypted directory, removes the original project and database volume, and restores into a new project. Both sites must respond through Caddy and the restored note must match. The test prints the time from starting the replacement to a working site. Record a separate recovery time on a clean Debian host before relying on this for production.

## Bring up a replacement

1. [Harden a fresh Debian VPS](guides/01-new-server.md). From the provider console, verify its SSH fingerprint and install a new deploy key if you use CI.
2. Recreate the rclone raw and crypt remotes as root with credentials from the recovery kit. Review the selected configuration archive and install only the settings you need. Create the same external Docker network and prepare the proxy. Keep production DNS pointing at its current target until the replacement passes its checks.
3. Restore app files and compose settings from a known-good revision. Create the Django sample without starting its web container or applying migrations. This example assumes the same PostgreSQL major version as the backup. Generate fresh database and app credentials for this sample. For a real app, supply any application secrets needed to decrypt restored data.

From the kit checkout on the replacement host:

```bash
sudo install -d -m 0755 /srv/django-notes &&
sudo cp -R examples/django-notes/. /srv/django-notes/ &&
sudo bash /srv/django-notes/scripts/make-env.sh notes.example.com &&
sudo docker compose -f /srv/django-notes/compose.yaml up -d --wait db &&
sudo rclone lsf -R --files-only backup-crypt:
```

Expect a healthy database and the encrypted remote’s dated backup paths. Record the backup timestamp. Data written after that time may need to be recreated.

## Restore and verify

Replace `<backup-folder>` and `<dump-filename>` with the selected path. This block targets a new database. If a previous restore attempt left the database non-empty, correct that on the disposable replacement before trying again.

```bash
sudo bash <<'SCRIPT'
set -euo pipefail
umask 077
cd /srv/django-notes
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
rclone copyto 'backup-crypt:<backup-folder>/<dump-filename>' "$work/notes.dump"
empty=$(docker compose exec -T db psql -U notes -d notes -Atc \
  "select count(*) from pg_catalog.pg_tables where schemaname = 'public'")
test "$empty" = 0
docker compose exec -T db pg_restore -U notes -d notes --exit-on-error --single-transaction \
  --no-owner --no-acl < "$work/notes.dump"
docker compose exec -T db psql -U notes -d notes -Atc 'select count(*) from notes_note'
docker compose up -d --build web
echo 'restore complete'
SCRIPT
```

Expect the row count from the selected backup and `restore complete`. Check representative records, uploads and application behaviour. Verify proxy routing and the health endpoint while you still control who can reach the replacement. Switch DNS and verify HTTPS, alerts and a new backup. Update the pinned SSH host key in CI after verifying it at the new provider console. Record the restore time and the age of the backup you used.
