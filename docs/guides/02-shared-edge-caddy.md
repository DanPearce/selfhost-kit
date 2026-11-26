# 02. Serve your apps with Caddy

The shared proxy owns ports 80 and 443. App services attach to the external `edge` network with one alias each. For a directly public Caddy setup, point DNS for each site at the server. Publish an AAAA record only when the service is reachable and filtered over IPv6.

## Install a plain HTTP check first

From this checkout on the server:

```bash
sudo install -d -m 0755 /srv/edge &&
sudo install -m 0644 templates/edge/compose.yaml /srv/edge/compose.yaml &&
printf ':80 {\n  respond "edge is up"\n}\n' | sudo tee /srv/edge/Caddyfile >/dev/null &&
sudo docker compose -f /srv/edge/compose.yaml config --quiet &&
sudo docker compose -f /srv/edge/compose.yaml up -d &&
curl -fsS http://127.0.0.1
```

Expect `edge is up`. If the container needs a moment, retry the curl check.

## Add HTTPS sites

Use [the example Caddyfile](../../templates/edge/Caddyfile.example). Remove the entry for any example app you have not deployed. Set your real domain and keep the upstream alias and port in sync with your Compose file. DNS and reachable ports allow Caddy to manage HTTPS certificates.

Prepare a candidate file. Validate it with Caddy, then copy the contents into the existing bind-mounted file and reload:

```bash
sudo docker run --rm -v /srv/edge/Caddyfile.new:/etc/caddy/Caddyfile:ro \
  caddy:2-alpine caddy validate --config /etc/caddy/Caddyfile &&
sudo cp /srv/edge/Caddyfile.new /srv/edge/Caddyfile &&
sudo docker compose -f /srv/edge/compose.yaml exec -T caddy caddy reload --config /etc/caddy/Caddyfile &&
echo 'Caddy reloaded'
```

Expect `Valid configuration` and `Caddy reloaded`. Check the site's HTTPS response from another connection. Keep the Caddy data volume for certificates. If you use a proxy ahead of Caddy, see the [optional Cloudflare recipe](12-cloudflare.md).
