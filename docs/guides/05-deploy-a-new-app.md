# 05. Deploy an app

Each app gets a folder under `/srv` and an independent Compose project. Keep the Compose file and code in your own repository. Connect the web container to `edge` using a unique alias. Put the database on an internal network without published ports.

## Static example

Copy the sample project into the server's app directory from this checkout:

```bash
sudo install -d -m 0755 /srv/static-site &&
sudo cp -R examples/static-site/. /srv/static-site/ &&
sudo docker compose -f /srv/static-site/compose.yaml up -d --build &&
sudo docker compose -f /srv/static-site/compose.yaml ps
```

Expect `web` to be `Up`. Point Caddy at `static-site-web:8080` and check that the page loads.

## Django and PostgreSQL example

Substitute the hostname you intend to use. Run from this checkout on a fresh server:

```bash
sudo install -d -m 0755 /srv/django-notes &&
sudo cp -R examples/django-notes/. /srv/django-notes/ &&
sudo bash /srv/django-notes/scripts/make-env.sh notes.example.com &&
sudo docker compose -f /srv/django-notes/compose.yaml up -d --wait db &&
sudo docker compose -f /srv/django-notes/compose.yaml build web &&
sudo docker compose -f /srv/django-notes/compose.yaml run --rm --no-deps -T web python manage.py migrate --noinput &&
sudo docker compose -f /srv/django-notes/compose.yaml up -d --no-build web &&
sudo docker compose -f /srv/django-notes/compose.yaml ps
```

Expect the database to be healthy, the migration to report `OK`, and the web container to be `Up`. Point Caddy at `django-notes-web:8000`. A GET of `/health/` returns `{"status":"ready"}` when the database and schema are available. The credentials were generated on the server. Keep the files private and out of Git.

Run a [backup and restore drill](03-backups.md), then [set up an outside monitor](04-alerts-and-monitoring.md). You can then add [automatic deploys](11-auto-deploy.md).
