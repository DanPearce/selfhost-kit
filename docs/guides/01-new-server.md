# 01. Build and harden a new Debian server

Use Debian 13 and keep your provider's console handy. Take a snapshot before changing access settings. The sample SSH user is `operator` and the sample address is `192.0.2.10`. Replace those values if you use different ones.

## Verify the SSH host key

From the provider console, get the host key fingerprint:

```bash
ssh-keygen -lf /etc/ssh/ssh_host_ed25519_key.pub
```

Expect an ED25519 fingerprint. When you first connect, compare the fingerprint shown by SSH with the console before accepting it.

## Set up the admin account

In the console or initial root session:

```bash
apt update && apt -y full-upgrade &&
apt -y install sudo openssh-server &&
adduser --gecos "" operator &&
usermod -aG sudo operator &&
id operator
```

Expect `operator` in the `sudo` group. From your workstation, create a passphrase-protected key if you need one, then test it:

```bash
ssh-keygen -t ed25519 -f ~/.ssh/selfhost-vps &&
ssh-copy-id -i ~/.ssh/selfhost-vps.pub operator@192.0.2.10 &&
ssh -t -i ~/.ssh/selfhost-vps operator@192.0.2.10 'sudo -v && echo sudo-ok'
```

Expect `sudo-ok`. Keep that session open while you test the next change from a second terminal.

## Require keys and check the provider image

Copy this repository to the server for setup. From its root, review the username in the template before installing it:

```bash
sudo install -m 0644 templates/hardening/00-selfhost-kit.conf /etc/ssh/sshd_config.d/00-selfhost-kit.conf &&
sudo sshd -t &&
sudo systemctl reload ssh &&
sudo sshd -T | grep -E '^(permitrootlogin|passwordauthentication|kbdinteractiveauthentication|pubkeyauthentication|allowusers) '
```

Expect root login, password login and keyboard-interactive login to show `no`, public-key authentication to show `yes`, and your admin user to be allowed. Open a fresh SSH session before closing the original. Test that a password-only SSH attempt is refused.

Check the provider's documentation for first-boot jobs that can restore root login, add a passwordless sudo account or retain a bootstrap credential. Use the console to fix the image-specific settings and rotate any bootstrap credential that was exposed. Inspect account names and effective settings without printing cloud-init user data or credential files. Retain cloud-init if the provider needs it for networking or recovery.

## Open only the ports you use

This assumes SSH uses TCP port 22 and Caddy is directly public. If you use a different SSH port, change that rule before enabling UFW:

```bash
sudo apt -y install ufw &&
sudo ufw default deny incoming &&
sudo ufw default allow outgoing &&
sudo ufw allow 22/tcp &&
sudo ufw allow 80/tcp &&
sudo ufw allow 443/tcp &&
sudo ufw allow 443/udp &&
sudo ufw show added &&
sudo ufw enable &&
sudo ufw status verbose
```

Expect `Status: active` and default deny for inbound connections. Confirm SSH still works from another terminal.

## Apply system updates, fail2ban and log limits

```bash
sudo apt -y install fail2ban unattended-upgrades &&
sudo install -m 0644 templates/hardening/20auto-upgrades /etc/apt/apt.conf.d/20auto-upgrades &&
sudo install -m 0644 templates/hardening/fail2ban-selfhost-sshd.local /etc/fail2ban/jail.d/selfhost-sshd.local &&
sudo install -d /etc/systemd/journald.conf.d &&
sudo install -m 0644 templates/hardening/journald-size.conf /etc/systemd/journald.conf.d/size.conf &&
sudo systemctl enable --now fail2ban &&
sudo systemctl restart fail2ban systemd-journald &&
sudo fail2ban-client status sshd
```

Expect an active SSH jail using the distribution's default thresholds. Use the console if you lock yourself out with repeated login failures.

If the server has no swap, consider a swap file sized for its workload. This example uses 2 GiB and assumes the filesystem supports swap files:

```bash
sudo test ! -e /swapfile &&
sudo install -m 0600 /dev/null /swapfile &&
sudo fallocate -l 2G /swapfile &&
sudo mkswap /swapfile &&
sudo swapon /swapfile &&
printf '%s\n' '/swapfile none swap sw 0 0' | sudo tee -a /etc/fstab >/dev/null &&
swapon --show
```

Expect `/swapfile` in the output. Run this step once.

## Set Docker to publish to loopback by default

Install Docker Engine and the Compose plugin from [Docker's Debian instructions](https://docs.docker.com/engine/install/debian/). Use `sudo docker`. Membership in the `docker` group grants root-equivalent access.

Docker manages its own packet-filter rules for published container ports. Configure loopback defaults for the built-in bridge and new custom bridge networks. An explicit publish address still takes precedence. On a fresh install, use the supplied daemon configuration. If you already have a configuration, merge the settings before restarting. The example uses Docker’s rotating local log driver:

```bash
sudo install -m 0644 templates/hardening/daemon.json /etc/docker/daemon.json &&
sudo dockerd --validate --config-file=/etc/docker/daemon.json &&
sudo systemctl restart docker &&
sudo bash <<'SCRIPT'
set -euo pipefail
network="kit-binding-$$"
container="$network-web"
cleanup() {
  docker rm -f "$container" >/dev/null 2>&1 || true
  docker network rm "$network" >/dev/null 2>&1 || true
}
trap cleanup EXIT
docker network create "$network" >/dev/null
for bridge in bridge "$network"; do
  docker run -d --rm --name "$container" --network "$bridge" -p 80 nginx:alpine >/dev/null
  address=$(docker port "$container" 80/tcp)
  [[ "$address" =~ ^127[.]0[.]0[.]1:[0-9]+$ ]]
  curl -fs --retry 5 --retry-all-errors --retry-delay 1 --max-time 5 "http://$address/" | grep -Fq 'Welcome to nginx!'
  printf 'Loopback HTTP check passed on %s\n' "$bridge"
  docker rm -f "$container" >/dev/null
done
SCRIPT
```

Expect `Loopback HTTP check passed` twice, once for each bridge. Docker applies the custom bridge default when a network is created. Review existing networks and each Compose port declaration before relying on the new setting. Confirm reachability from outside the server as part of the launch checklist. [Docker’s port publishing documentation](https://docs.docker.com/engine/network/port-publishing/)

## Create the edge network

Docker chooses the subnet for this shared bridge. Caddy finds the web containers by their Compose aliases.

```bash
sudo docker network create edge &&
sudo docker network inspect edge --format '{{index .Options "com.docker.network.bridge.host_binding_ipv4"}}'
```

Expect `127.0.0.1`. Reboot from the console when ready, reconnect over SSH and check `systemctl --failed`, the effective SSH settings, UFW and Docker. Then set up [shared Caddy](02-shared-edge-caddy.md).
