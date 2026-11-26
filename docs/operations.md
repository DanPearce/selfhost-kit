# Operate the server

Start with the [monthly checklist](guides/08-monthly-maintenance.md) and pick a quiet window for planned changes. Keep the provider console available whenever you change SSH, firewall rules or networking.

## Check the baseline

From the kit checkout on the server:

```bash
sudo bash scripts/selfhost-doctor.sh
```

Expect `0 failed checks`. The script reads the effective SSH and firewall configuration, the Docker bridge and running containers’ port bindings, the SSH jail, disk use and the most recent backup marker if installed. It supports the kit’s Debian 13 layout and prints a result for each check. It checks local settings after a reboot. Use independent probes for external reachability, DNS, HTTPS and monitoring delivery.

## Check backups and storage

Run on the server after you have scheduled the backup:

```bash
sudo /usr/local/sbin/selfhost-backup-check &&
sudo docker system df &&
sudo journalctl --disk-usage
```

Expect a recent successful backup. Compare Docker and journal use with the size of the disk. Schedule an alert for low free space and leave room for one new image, a database dump and temporary restore files. Check a local backup failure through the private backup log. An alert from the outside monitor still matters when the entire server is unreachable.

Keep a recovery copy the server’s routine backup credential cannot erase. Storage retention or a separately managed second copy can provide that safeguard. Check that you can still decrypt and restore it using the credentials in your recovery kit.

## Check the public site from outside

From a workstation or external monitor, replace the example hostname:

```bash
curl -fsS --max-time 15 https://notes.example.com/health/
```

Expect the ready response. Check a representative page as well. If you use the optional proxy recipe, test that direct web ingress to the origin is blocked on every address family you expose. Keep any addresses and output from that test private. Use [troubleshooting](troubleshooting.md) if the checks disagree.

## Plan changes and review the result

1. Record the currently working app revisions and what you are changing in a private change note. Confirm a recent backup before changing the database.
2. Make one change and check the application, proxy and backup before moving on.
3. Rehearse [upgrades](upgrades.md) and use the [access rotation guide](rotate-access.md) for keys and storage access.
4. When changing the boot path or firewall, schedule a reboot and run the baseline checks after reconnecting. Recheck HTTPS externally.
5. Periodically restore on a replacement host using [the recovery guide](recovery.md). Record how old the selected backup was and how long it took to restore service.
