# 10. Private repository CI runners

Use GitHub-hosted runners for public repositories. This example uses Docker-in-Docker for trusted jobs in a private repo. Each job can control its own privileged daemon. Pick a separate runner machine and keep customer data, deployment credentials and the host Docker socket away from job containers.

## Give each Linux runner its own project

[The template](../../templates/runner/) starts one agent and one engine. The engine listens on a Unix socket mounted into that project's agent. Sharing the workspace lets the engine see bind-mounted files from a job. The agent shares the engine's network namespace so job services can be reached on localhost.

From this checkout on the runner machine, create the first project directory. Give each later project a different directory name to keep its socket, state and workspace volumes separate:

```bash
sudo install -d -m 0700 /opt/selfhost-ci/blue &&
sudo install -m 0644 templates/runner/compose.yaml templates/runner/Dockerfile templates/runner/entrypoint.sh /opt/selfhost-ci/blue/ &&
sudo touch /opt/selfhost-ci/blue/.env &&
sudo chmod 0600 /opt/selfhost-ci/blue/.env &&
sudoedit /opt/selfhost-ci/blue/.env
```

Expect an editor. Set `RUNNER_REPOSITORY` to the trusted private `owner/repository`, a unique `RUNNER_NAME`, and the `RUNNER_VERSION` and `RUNNER_SHA256` from the [official runner release](https://github.com/actions/runner/releases) for your CPU. Set `RUNNER_LABELS` if you want a label other than `kit-container`.

Get the short-lived registration token from the private repository's runner settings. From a console on the runner machine:

```bash
sudo bash <<'SCRIPT'
set -euo pipefail
cd /opt/selfhost-ci/blue
umask 077
IFS= read -rs -p 'Short-lived registration token: ' token </dev/tty
printf '\n' >/dev/tty
test -n "$token"
printf '%s\n' "$token" > registration-token
unset token
chmod 0444 registration-token
docker compose up -d --build
docker compose ps
SCRIPT
```

Expect a healthy engine and an agent that shows online in GitHub. The agent reads the token from the bind mount during registration. Keep the project directory root-only. Once the agent is online, clear the token while keeping the mount target:

```bash
sudo truncate -s 0 /opt/selfhost-ci/blue/registration-token &&
sudo test ! -s /opt/selfhost-ci/blue/registration-token &&
echo 'registration token cleared'
```

Expect `registration token cleared`. For two concurrent jobs, repeat these steps in a second directory such as `/opt/selfhost-ci/green` with a different runner name. Start with one project and check resource use before adding another. Registration state stays in each project's private volume.

## Schedule cleanup

Install the unit from this checkout. It prunes old build cache in the runner's engine and skips the scheduled run if the agent is busy or unavailable:

```bash
sudo install -m 0755 templates/runner/cleanup.sh /usr/local/sbin/selfhost-ci-cleanup &&
sudo install -m 0644 templates/runner/selfhost-ci-cleanup@.service templates/runner/selfhost-ci-cleanup@.timer /etc/systemd/system/ &&
sudo systemctl daemon-reload &&
sudo systemctl enable --now selfhost-ci-cleanup@blue.timer &&
systemctl list-timers selfhost-ci-cleanup@blue.timer --no-pager
```

Expect a scheduled timer for the first project. Enable its own timer instance for each additional directory. Drain and stop a runner before manually clearing its workspace or volumes.

## A Mac runner

Use a dedicated standard macOS account with its own home directory. Sign into that account and follow GitHub's runner download and configuration instructions for a trusted private repository. Verify the archive checksum. In that account's terminal:

```bash
cd ~/actions-runner &&
./svc.sh install &&
./svc.sh start &&
./svc.sh status
```

Expect the agent to be running and GitHub to show it online. Use a private job label for work that needs macOS. Keep the dedicated account logged in for the launch agent and prevent the host from sleeping during jobs.
