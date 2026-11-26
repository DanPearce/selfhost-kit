# 00. How it fits together

```text
visitor -> HTTPS -> shared Caddy -> private edge network -> app web container
                                                            |
                                                     private DB network
                                                            |
                                                        PostgreSQL
```

Caddy is the only service that publishes web ports. Each app has its own Compose project. Only web services that Caddy needs to reach join the shared `edge` bridge. Each database stays on its app's internal network and publishes no ports.

The examples use `/srv/edge`, `/srv/static-site` and `/srv/django-notes`. Replace `site.example.com` and `notes.example.com` with domains you control. Example IP addresses are reserved for documentation.

Store credentials on the server with owner-only permissions. Generate them on the server and keep recovery credentials in a password manager. Each app gets its own database credentials. Each server gets a dedicated backup remote.

Start with a manual deploy and a successful restore drill. Add GitHub Actions after those work. Use the [launch checklist](../launch-checklist.md) before serving real traffic.
