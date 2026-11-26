# Troubleshooting

Keep the provider console open for changes that might affect SSH. Run the checks on the machine named in each section. Keep server addresses, credentials and diagnostic logs private when asking for help.

## I can’t SSH in

From the provider console on the server:

```bash
sudo sshd -t &&
systemctl is-active ssh &&
sudo sshd -T | grep -E '^(permitrootlogin|pubkeyauthentication|passwordauthentication|allowusers) ' &&
sudo ufw status
```

Expect `active`, public-key authentication enabled, and your admin account in the allowed list if one is configured. Check the firewall allows the SSH port you chose. If the service or config is wrong, correct it from the console, test again, then try a second SSH session before closing the console.

## HTTPS stopped working

From a workstation, substitute your own hostname:

```bash
curl -fsS --max-time 10 -o /dev/null -w 'HTTP %{http_code}\n' https://site.example.com/
```

Expect the site’s normal success response, typically `HTTP 200`. A name lookup error points to DNS. A certificate error calls for checking the hostname and the certificate presented by the public endpoint. With Cloudflare, also check the origin mode and certificate separately. Follow the [Caddy guide](guides/02-shared-edge-caddy.md) to validate Caddy before reloading settings.

## Caddy returns 502

On the server:

```bash
sudo docker compose -f /srv/edge/compose.yaml ps &&
sudo docker compose -f /srv/django-notes/compose.yaml ps &&
sudo docker network inspect edge --format '{{range .Containers}}{{println .Name}}{{end}}'
```

Expect Caddy and the app web container to be running on `edge`, with the database healthy on its own network. Check that Caddy uses the app’s network alias and container port. If the web container is stopped or restarting, inspect its Compose logs locally before changing the proxy.

## A deploy failed

On the server:

```bash
sudo tail -n 30 /var/log/deploy-app.log
```

Look for the failed stage and, if applicable, the retained image ID that was restored. Verify the public health endpoint and running image using the [deploy guide](guides/11-auto-deploy.md). A failed database migration may need the [restore guide](recovery.md).

## The disk is full

On the server:

```bash
df -h / /var/lib/docker &&
sudo docker system df &&
sudo journalctl --disk-usage
```

Find whether volumes, build cache, images or system logs are growing. Keep the database volumes and retained rollback images. Remove disposable data after identifying it, or increase the disk if the space is needed for active services.
