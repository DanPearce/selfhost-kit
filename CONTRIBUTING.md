# Contributing

Open an issue for documentation errors or suggestions. Include the guide and step, your Debian or Docker Compose version, what you expected and a short sanitised excerpt. Use the sample apps for reproduction and redact IPs, account names, credentials and paths that identify your infrastructure. See [SECURITY.md](SECURITY.md) for security reports.

## Test a change

Start with the local lab:

```bash
bash scripts/lab.sh
bash scripts/lab.sh check
bash scripts/lab.sh stop
bash scripts/lab.sh recovery-drill
```

For the whole suite, run `bash scripts/check-kit.sh` as a regular user. You can also run the focused checks individually. The firewall test starts a privileged Docker-in-Docker container and applies its test rules inside that container.

```bash
bash scripts/tests/portfolio-deploy.test.sh
bash scripts/tests/rollback-image.test.sh
bash scripts/tests/save-origin-certs.test.sh
bash scripts/tests/cf-origin-check-caddy.test.sh
bash scripts/tests/cloudflare-client-ip.test.sh
bash scripts/tests/cf-origin-firewall.test.sh
bash scripts/tests/postgres-upgrade.test.sh
```

Run these checks locally with generated credentials. For guide changes, check the links and try the commands on a disposable machine. State which checks you ran and what still needs live hardware or a provider account.

Use one copy-pasteable block for each server step and show what success looks like. Use reserved example names and addresses. Generate any test credentials at run time.
