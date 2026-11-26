# 08. Monthly maintenance

Start with the [server checks](../operations.md#check-the-baseline).

- [ ] Install pending security updates. If you reboot, verify SSH, firewall, proxy, apps and scheduled jobs.
- [ ] Check disk space, memory and swap. Review unexpected log growth.
- [ ] Review SSH accounts, deployed public keys, GitHub Environment secrets and backup access.
- [ ] Confirm the shared Caddy is the only web service publishing ports. Check the firewall from an outside machine.
- [ ] Confirm the most recent encrypted backup and freshness check succeeded. Repeat a restore drill at least quarterly and after a storage or schema change.
- [ ] Check monitors and certificate expiry. Test that an alert still reaches the monitored inbox.
- [ ] Review dependency updates and rebuild images as needed. Keep an app inventory and current recovery notes.
- [ ] If you use the optional Cloudflare recipe, confirm the origin filter is enabled, then test proxied access and verify direct access is blocked.
