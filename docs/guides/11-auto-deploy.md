# 11. Deploy from GitHub Actions over SSH

Start with a working [manual deployment](05-deploy-a-new-app.md) and a pinned, known-good build. The sample uses GitHub-hosted runners. On a push to protected `main`, the workflow tests the app and sends the full commit ID over SSH. The server checks the configured repository's current `main`, backs up before a Django migration and restores a copy of the previous local image if a deploy fails. A database migration may need a separate restore.

## Install the server tools

The example deployment supports publicly readable GitHub app repositories. Each repo needs its Dockerfile at its root and a `scripts/check.sh` for CI. The script expects one web container per app and a Compose image with a tag or a Compose-generated image name. Use an app directory under `/srv` named after the slug in the deploy configuration. Keep the directory, Compose files and local build state under root control. The Compose examples use `APP_BUILD_CONTEXT` as a public Git URL pinned to a full commit. Build from the known-good commit before turning on automatic deploys and leave that URL in the app's root-only `.env`.

Run from this checkout on the server:

```bash
sudo install -d -m 0700 /etc/selfhost-kit &&
sudo install -m 0755 scripts/deploy-app.sh /usr/local/sbin/deploy-app &&
sudo install -m 0755 scripts/deploy-app-ssh.sh /usr/local/bin/deploy-app-ssh &&
sudo install -m 0600 templates/deploy/deploy-apps.conf /etc/selfhost-kit/deploy-apps.conf &&
sudoedit /etc/selfhost-kit/deploy-apps.conf &&
sudo adduser --disabled-password --gecos "" app-deployer &&
sudo visudo -cf templates/deploy/sudoers-app-deployer &&
sudo install -m 0440 templates/deploy/sudoers-app-deployer /etc/sudoers.d/app-deployer &&
sudo visudo -c
```

In the deploy configuration, remove unused rows and set each app's GitHub repository, HTTPS health-check URL and type. Use `django` to run the backup and the example migration command. The health endpoint must return HTTP 200 directly. Set it to bypass caching, including any CDN cache. The script also checks that the running container uses the image it just built. Expect the sudoers checks to report `parsed OK`.

## Give each app one key

Generate a dedicated Ed25519 key pair on a trusted workstation for each app. The private half goes in the app repository's `production` Environment. Protect `main`, require app checks and allow deployments in the environment only from `main`. Set `DEPLOY_HOST`, `DEPLOY_HOST_KEY` (the verified known_hosts line), and `DEPLOY_SSH_KEY` as Environment secrets. Verify the host key fingerprint against the server console before storing it. See [GitHub's environment settings](https://docs.github.com/en/actions/how-tos/deploy/configure-and-manage-deployments/manage-environments).

On the server, put each public key on one line in the deploy user's `authorized_keys`. Prefix the key with the restriction below and set the app slug to match your config. Paste the real public half after the closing quote and a space:

```text
restrict,command="/usr/local/bin/deploy-app-ssh static-site"
```

Run from the server console or keep an admin session open. The editor opens the empty or existing key file first, then the SSH drop-in. Add `app-deployer` to the existing `AllowUsers` rule and keep your admin user in it:

```bash
sudo install -d -m 0700 -o app-deployer -g app-deployer /home/app-deployer/.ssh &&
sudo -u app-deployer touch /home/app-deployer/.ssh/authorized_keys &&
sudo chmod 0600 /home/app-deployer/.ssh/authorized_keys &&
sudoedit /home/app-deployer/.ssh/authorized_keys /etc/ssh/sshd_config.d/00-selfhost-kit.conf &&
sudo sshd -t &&
sudo systemctl reload ssh &&
sudo sshd -T | grep '^allowusers '
```

Expect both the admin and deploy accounts to be listed. From a workstation, try an SSH command such as `true` using the deploy key. Expect `deploy: invalid app or commit`. This checks that the forced command is active. Use your dedicated key when verifying a deployment to a disposable server.

## Enable the workflow

Copy [the template workflow](../../templates/deploy/ci-deploy.yml) to `.github/workflows/ci-deploy.yml` in your app repo. Review the test command for your app. Only the `push` job on `main` can deploy. Its public output is a fixed status line. Read `/var/log/deploy-app.log` on the server if a deployment needs investigation. The log, host address, host key and build output belong outside public job output.

The deploy script retains the previous container image before building. It can restart that image with builds and pulls disabled. Keep the retained images when cleaning up Docker. If a deploy applies a schema change and then fails, restoring the previous image leaves the database change in place. Use your restore drill if the old code needs the earlier database state. To revert a deployed change permanently, revert it on `main` and let the normal checks and deployment run.

## Verify the running release

From the app directory on the server, check the known-good revision. This example uses the static app. Substitute its full commit ID:

```bash
sudo bash <<'SCRIPT'
set -euo pipefail
cd /srv/static-site
commit='<full-commit-id>'
expected=$(docker image inspect --format '{{.Id}}' "selfhost-kit-release/static-site:$commit")
running=$(docker compose ps --quiet web)
test "$(docker inspect --format '{{.Image}}' "$running")" = "$expected"
echo 'expected release is running'
SCRIPT
```

Expect `expected release is running`. After a rollback, the private deploy log records the restored image ID. Inspect the running container and compare it with that entry. Verify the public health endpoint separately.
