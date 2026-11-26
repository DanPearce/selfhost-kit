# 03. Back up and restore

Keep an encrypted copy off the VPS. The backup script snapshots selected server configuration, calls each installed application hook and uploads a timestamped folder through an rclone `crypt` remote. The examples keep local copies for seven days and remote files for 45 days. Set `BACKUP_LOCAL_DAYS` and `BACKUP_REMOTE_DAYS` if you need different retention. Use a dedicated remote because the script expires files throughout that remote. Store the encryption password and salt where you can retrieve them if the server is lost.

## Configure the storage

Use a private object storage bucket and credentials scoped to that bucket. Give each server its own storage credentials and verify that the key is denied access to a different bucket you control. In rclone, create a raw backend, then a `crypt` remote named `backup-crypt` pointing to its bucket or prefix. Enable filename encryption and keep the recovery values in a password manager. Run the wizard as root because the scheduled backup also runs as root.

```bash
sudo apt -y install rclone cron &&
sudo rclone config &&
sudo rclone lsf backup-crypt: &&
echo 'backup remote reachable'
```

Expect `backup remote reachable`. For object storage, restrict credentials to the backup bucket or prefix. With SFTP, use a dedicated account scoped to its backup directory. Choose a backend from [rclone's storage options](https://rclone.org/overview/) and check that the underlying destination shows encrypted filenames after the first upload.

## Install and run a backup

From this checkout on the server, after the database example is running:

```bash
sudo install -d -m 0700 /etc/selfhost-backup.d /var/backups/selfhost-kit &&
sudo install -m 0750 scripts/selfhost-backup.sh /usr/local/sbin/selfhost-backup &&
sudo install -m 0750 scripts/selfhost-backup-check.sh /usr/local/sbin/selfhost-backup-check &&
sudo install -m 0700 examples/django-notes/backup-hook.sh /etc/selfhost-backup.d/django-notes.sh &&
sudo /usr/local/sbin/selfhost-backup &&
sudo /usr/local/sbin/selfhost-backup-check &&
sudo rclone lsf -R --files-only backup-crypt:
```

Expect `backup ok`, `backup fresh`, and a dated folder containing a database dump. Install only hooks for apps present on this server. Keep hooks root-owned. If you use custom Caddy or SSH configuration, check which files the backup includes and keep secrets outside those files.

## Restore into a new database

Replace the two quoted path values with the folder and filename shown above. Run on the server. This example creates a uniquely named scratch database, checks a row count, and removes the scratch database when the command ends:

```bash
sudo bash <<'SCRIPT'
set -euo pipefail
umask 077
cd /srv/django-notes
folder='<backup-folder>'
dump='<dump-filename>'
scratch="restore_$(date +%s)_$$"
work=$(mktemp -d)
created=0
cleanup() {
  if (( created )); then docker compose exec -T db dropdb -U notes "$scratch"; fi
  rm -rf -- "$work"
}
trap cleanup EXIT
rclone copyto "backup-crypt:$folder/$dump" "$work/notes.dump"
docker compose exec -T db createdb -U notes "$scratch"
created=1
docker compose exec -T db pg_restore -U notes -d "$scratch" --exit-on-error --no-owner --no-acl < "$work/notes.dump"
docker compose exec -T db psql -U notes -d "$scratch" -Atc 'select count(*) from notes_note'
echo 'restore drill passed'
SCRIPT
```

Expect a plausible row count, then `restore drill passed`. Compare the count with what was present at backup time. Repeat this drill after moving a database and periodically afterwards. Practise [recovering the whole VPS](../recovery.md) before depending on it.

To recover from a failed data migration, pause writes, take a fresh backup of the current state and restore the last known good dump into a new database before switching the app to it. A code rollback leaves the schema and data as they are.

## Schedule it

```bash
sudo install -m 0644 templates/backup/selfhost-backup.cron /etc/cron.d/selfhost-backup &&
sudo systemctl enable --now cron &&
systemctl is-active cron
```

Expect `active`. The example cron file starts the backup at 01:40 and checks it at 11:20 in the server’s time zone. Adjust both times to suit your host. Keep the freshness check after the backup window and use `BACKUP_MAX_AGE_HOURS` if you need to change its default 32-hour limit. Set up [alerts](04-alerts-and-monitoring.md) before relying on the schedule.
