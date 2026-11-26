# Validation record

The public sample stack was exercised on two independent Debian 13 ARM64 virtual machines with Docker Engine 29.10.1 and Docker Compose 5.8.0. The guests used generated data and credentials.

| Check | Result |
| --- | --- |
| Debian baseline | OpenSSH required keys, UFW had default-deny ingress and the Fail2ban SSH jail was active. |
| Docker port publishing | A disposable HTTP server bound to loopback on Docker's default bridge and on a newly created custom bridge. The server check detected a separate test container with a non-loopback port. |
| Sample apps | Caddy served the static and Django sites over HTTPS with a locally trusted CA. The Django health route was ready and PostgreSQL had no published port. |
| Backup | The installed backup script wrote an encrypted database dump and updated the success marker. |
| Replacement host | With the primary VM stopped, the second VM restored the sample note from the copy held outside the primary and served it over HTTPS. The restore, image builds and HTTPS checks took 36 seconds on the already configured VM. |
| Reboot | The replacement still served both sites and the restored note after an actual VM restart. The server checks and backup freshness passed, and cron was active. |
| Local suites | The deploy, proxy, firewall and certificate tests, cached-image rollback, PostgreSQL 17 to 18 migration and local encrypted recovery passed. |

The 36-second result covers a tiny sample on a locally configured replacement. Estimate your own recovery time using a representative backup and include time to get a replacement server ready.

## Repeat the checks

Run the [local test suite](../README.md#validation-and-testing). For the server rehearsal, follow the [Debian setup](guides/01-new-server.md), then run the [server checks](operations.md#check-the-baseline). Bring up the sample apps, create a recognisable record and perform an encrypted backup. Use a second blank guest and follow the [replacement instructions](recovery.md), with the original guest shut down.

For a public setup, use the [launch checklist](launch-checklist.md) to verify your own domain, public certificate issuance, externally reachable ports, external storage, mail delivery and any live deploys.
