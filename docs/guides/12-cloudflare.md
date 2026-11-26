# 12. Optional Cloudflare origin protection

The main guide uses direct Caddy HTTPS. This option adds Cloudflare as the public proxy and limits IPv4 web traffic to Cloudflare's published ranges. The firewall template uses Docker's iptables backend and covers only IPv4. Disable public IPv6 ingress at the provider before using this recipe, and verify there is no other route to the origin. Keep console access and verify proxied and direct access independently.

## Set up proxied DNS and the origin certificate

Create a proxied DNS record and select **Full (strict)**. Create an Origin CA certificate covering only the hostnames on this server. Use the [Cloudflare Origin CA instructions](https://developers.cloudflare.com/ssl/origin-configuration/origin-ca/) for the provider steps. Caddy's certificate and key live in `/srv/edge/certs`, outside Git. Install the key with mode 0600.

On macOS, the included helper can copy the certificate and key over a verified SSH connection. Prepare the destination directory on the server so the admin can write certificates there. The following workstation command assumes an SSH alias `selfhost-vps` with its host key already trusted. Replace the certificate names and alias:

```bash
ssh -t selfhost-vps 'sudo install -d -m 0700 -o operator -g operator /srv/edge/certs' &&
ssh-add ~/.ssh/selfhost-vps &&
bash scripts/save-origin-certs.sh selfhost-vps notes.example.com=notes.example.com
```

Expect the helper to confirm a matching certificate and key and clear the clipboard.

Use the [Cloudflare Caddyfile](../../templates/edge/cloudflare/Caddyfile.example) and [Compose template](../../templates/edge/cloudflare/compose.yaml). Substitute your hostnames and certificate paths and review the [current trusted IPv4 ranges](https://www.cloudflare.com/ips/). Validate the new Caddyfile with the certificate mount before switching. The Compose template publishes TCP 80 and 443. The allowed addresses can supply the visitor address. Verify the app accepts forwarded values only from proxies you control.

## Apply the origin firewall

Run from this checkout on the server after confirming the proxied site responds. The firewall picks the default IPv4 interface. Inspect it first if the host has multiple routes. This first application schedules an automatic rollback:

```bash
sudo install -m 0755 scripts/cf-origin-firewall.sh /usr/local/sbin/cf-origin-firewall &&
sudo install -m 0755 scripts/cf-origin-check-caddy.sh /usr/local/sbin/cf-origin-check-caddy &&
sudo systemd-run --on-active=10min --unit=cf-origin-undo /usr/local/sbin/cf-origin-firewall remove &&
sudo /usr/local/sbin/cf-origin-firewall apply &&
sudo /usr/local/sbin/cf-origin-firewall status
```

Expect a count of allowed ranges and active rules. From outside, verify that the proxied site still responds and that a direct IPv4 request cannot bypass the filter. Verify outgoing connections from a container and a second SSH session. If a check fails, let the rollback run or remove the filter from the console.

When all checks pass, install the boot service and the daily refresh timer:

```bash
sudo install -m 0644 templates/edge/cloudflare/cf-origin-firewall.service templates/edge/cloudflare/cf-origin-firewall.timer /etc/systemd/system/ &&
sudo systemctl daemon-reload &&
sudo systemctl enable --now cf-origin-firewall.service cf-origin-firewall.timer &&
sudo systemctl stop cf-origin-undo.timer &&
systemctl list-timers cf-origin-firewall.timer --no-pager
```

Expect `cf-origin-firewall.timer` to be scheduled. The refresh checks the Caddy trust list and alerts when new IPv4 ranges are missing. Reboot during a maintenance window and repeat the proxied, direct-origin and outgoing connection checks.
