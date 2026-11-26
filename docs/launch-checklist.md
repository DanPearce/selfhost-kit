# Launch checklist

- [ ] Console recovery works. Verify key-only SSH from a second workstation session.
- [ ] The [read-only server checks](operations.md#check-the-baseline) pass.
- [ ] UFW and Docker expose only the intended addresses and ports.
- [ ] Caddy can serve HTTPS for every site. Verify DNS and certificates from outside.
- [ ] Each app has a distinct Compose project. Database services only join their own app network.
- [ ] Backups go to a dedicated encrypted remote. Restore a dump into a separate database, then [rehearse recovery on a replacement host](recovery.md).
- [ ] Test a server alert and an outside outage alert.
- [ ] For GitHub deploys, check the forced command, host-key pin, `main` protection and the public job log.
- [ ] Reboot once. Verify the proxy, apps, firewall and scheduled jobs come back.
- [ ] If you use multiple environments, use separate credentials and storage per environment.
