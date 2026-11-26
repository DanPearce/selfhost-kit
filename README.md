# Selfhost Kit

A practical guide to running a few small web apps on one Debian VPS. You’ll set up a shared HTTPS proxy, deploy two sample apps, and practise restoring a backup before putting real data on the server.

## Contents

1. [Goals and audience](#goals-and-audience)
2. [Design](#design)
3. [Try the local lab](#try-the-local-lab)
4. [Deploy to a VPS](#deploy-to-a-vps)
5. [Recovery and troubleshooting](#recovery-and-troubleshooting)
6. [Operate and upgrade the server](#operate-and-upgrade-the-server)
7. [Validation and testing](#validation-and-testing)
8. [Contributing and licence](#contributing-and-licence)

## Goals and audience

Selfhost Kit is for developers who know their way around a terminal and want to run a few small services themselves. Each server step has an expected result so you can check your progress. Start with a static site, then add a database-backed app when you’re ready.

You’ll need Docker Compose and OpenSSL for the local lab. For a public deployment, bring a Debian 13 VPS with console access, a domain you control and a place to keep encrypted backups off the server.

## Design

```mermaid
flowchart LR
    Reader["Visitor"] --> Edge["Shared Caddy proxy"]
    Edge --> Static["Static site"]
    Edge --> Django["Django app"]
    Django --> DB[("PostgreSQL")]
    DB -.->|Encrypted backup| Storage[("Off-site storage")]
```

Each app runs in its own Compose project. Caddy reaches the web containers over a shared Docker network. PostgreSQL lives on the notes app’s internal network. The lab uses these same app templates and binds Caddy to a loopback port. [How the pieces fit together](docs/guides/00-overview.md)

## Try the local lab

From this checkout, run:

```bash
bash scripts/lab.sh
```

Expect `Lab ready` followed by two local URLs. Open them to check the static page and the sample note. The lab generates credentials and inserts a sample note. It picks a free loopback port.

```bash
bash scripts/lab.sh check
bash scripts/lab.sh stop
```

Expect both sites to respond and PostgreSQL to have no published port. The stop command removes the lab containers, volumes, sample data and generated credentials.

## Deploy to a VPS

1. [Set up and harden Debian](docs/guides/01-new-server.md).
2. [Configure Caddy](docs/guides/02-shared-edge-caddy.md) and [deploy your first app](docs/guides/05-deploy-a-new-app.md).
3. [Set up encrypted backups](docs/guides/03-backups.md) and [test alerts and monitoring](docs/guides/04-alerts-and-monitoring.md).
4. Use the [launch checklist](docs/launch-checklist.md) before serving real traffic.

[Automatic deploys](docs/guides/11-auto-deploy.md) are optional. The example uses GitHub-hosted runners, a per-app SSH key and a retained image for rollback. There are separate guides for [Cloudflare origin protection](docs/guides/12-cloudflare.md), [moving an existing app](docs/guides/06-moving-an-app-and-its-data.md) and [monthly maintenance](docs/guides/08-monthly-maintenance.md).

## Recovery and troubleshooting

Practise rebuilding the sample stack from an encrypted backup before relying on it:

```bash
bash scripts/lab.sh recovery-drill
```

Expect `Recovery drill passed`. The rehearsal removes the first lab and restores the note into a new project with fresh volumes and credentials. It simulates off-site storage with a separate encrypted directory. Use the [fresh VPS recovery guide](docs/recovery.md) for a real replacement and the [troubleshooting guide](docs/troubleshooting.md) for common failures.

## Operate and upgrade the server

Use the [operating guide](docs/operations.md) to check the Debian baseline, backup freshness and public site. The [upgrade guide](docs/upgrades.md) covers app updates and a PostgreSQL major-upgrade rehearsal. Use the [access rotation guide](docs/rotate-access.md) to replace SSH keys and backup credentials.

## Validation and testing

Run the local suites and both recovery and database-upgrade drills from this checkout:

```bash
bash scripts/check-kit.sh
```

Expect `Selfhost Kit checks passed.`

| Check | What it verifies |
| --- | --- |
| Local lab and recovery drill | Both apps respond through Caddy, the database is private, and encrypted sample data can be recovered |
| Deploy and local-image rollback tests | The script verifies the running image, keeps diagnostics out of caller output, and starts the retained image without building or pulling it |
| PostgreSQL upgrade drill | A logical dump restores into a separate newer database |
| Cloudflare, proxy and certificate tests | The sample IPv4 filter and proxy header handling, plus certificate input checks |

The [validation record](docs/validation.md) describes the two-VM Debian recovery rehearsal. The [contribution guide](CONTRIBUTING.md) lists the commands for each local suite. The live VPS checklist covers DNS, TLS, mail delivery, backup access and reboot recovery on your own server. The optional Cloudflare filter covers IPv4. Use GitHub-hosted runners for public repositories.

## Contributing and licence

[Contribute or report a documentation issue](CONTRIBUTING.md). Use the [security policy](SECURITY.md) for private reports. The kit is available under the [MIT licence](LICENSE).
