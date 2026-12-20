# Docker

Workloads run as Docker Compose stacks. Ansible copies each stack to its host,
renders the environment file when needed, and reconciles it with
`community.docker.docker_compose_v2`. There is no separate Docker deployment
script.

## Stacks

| Stack | Host | Deploy path | Services |
| --- | --- | --- | --- |
| [`docker/cloud-storage/`](../../docker/cloud-storage/) | `cloud-storage` VM | `cloud_storage.deploy.path` | Immich, Valkey, PostgreSQL, FileBrowser Quantum. |
| [`docker/dns/`](../../docker/dns/) | `dns` VM | `dns.deploy.path` | Traefik, AdGuard Home. |
| [`docker/monitoring/`](../../docker/monitoring/) | `monitoring` LXC | `monitoring.deploy.path` | Grafana, Prometheus, Uptime Kuma, one-shot Kuma setup. |

## Cloud storage stack

[`docker/cloud-storage/compose.yml`](../../docker/cloud-storage/compose.yml) runs:

| Service | Image | Port | Data |
| --- | --- | --- | --- |
| `immich-server` | `ghcr.io/immich-app/immich-server:release` | `2283` | `/tank/immich` → `/usr/src/app/upload`. |
| `redis` | `docker.io/valkey/valkey:9` | internal | Compose volume. |
| `database` | `ghcr.io/immich-app/postgres:18-vectorchord0.5.3-pgvector0.8.1` | internal | `immich-postgres` volume. |
| `filebrowser` | `ghcr.io/gtsteffaniak/filebrowser:stable` | `8080` → `80` | `/tank/filebrowser/folder`, `/tank/filebrowser/data`. |

Immich waits for Valkey and PostgreSQL. Its database credentials are set in the
Compose file for a self-contained homelab; change them in one place if you
expose the stack beyond a trusted network. The application data is on
`/tank/immich`, a virtiofs mount from the Proxmox ZFS pool unless
`storage.virtiofs_shares` is disabled.

FileBrowser runs as UID/GID `1000`. The Ansible playbook creates
`/tank/filebrowser/data/config.yaml` if it is missing and sets ownership on the
mounted paths. The config maps `/folder` as the only source.

See [Cloud storage](cloud-storage.md) for the host and first-login details.

## DNS stack

[`docker/dns/compose.yml`](../../docker/dns/compose.yml) runs:

| Service | Image | Ports | Configuration |
| --- | --- | --- | --- |
| `traefik` | `traefik:v3.8.0` | `80`, `443` | `traefik/traefik.yml`, `traefik/dynamic.yml`, `traefik-acme` volume. |
| `adguardhome` | `adguard/adguardhome:v1.0.0` | `53/tcp`, `53/udp`, `3000` | `${DNS_DATA_PATH}/adguard/conf`, `adguard-work` volume. |

Traefik reads the Cloudflare token from `CF_DNS_API_TOKEN` and also exports it
as `CLOUDFLARE_DNS_API_TOKEN`, which is the name its Cloudflare DNS-01 provider
expects. Ansible writes the `.env` with mode `0600`.

AdGuard's configuration is rendered by Ansible to
`dns.data_path/adguard/conf/AdGuardHome.yaml`, outside the stack directory, so
copying the stack cannot delete it. The template is
[`ansible/templates/AdGuardHome.yaml.j2`](../../ansible/templates/AdGuardHome.yaml.j2).

Traefik routers and backends are in
[`docker/dns/traefik/dynamic.yml`](../../docker/dns/traefik/dynamic.yml). They point
at the Cloud Storage VM address; the domain and wildcard certificate are in
`traefik.yml`. If you change `dns.domain`, update both Traefik files and the
AdGuard template. See [DNS](dns.md).

## Monitoring stack

[`docker/monitoring/compose.yml`](../../docker/monitoring/compose.yml) runs:

| Service | Image | Port | Data |
| --- | --- | --- | --- |
| `grafana` | `grafana/grafana:11.6.0` | `3000` | `grafana-data` volume, provisioned datasource and dashboard. |
| `prometheus` | `prom/prometheus:v3` | `9090` | `prometheus-data` volume, `prometheus/prometheus.yml`. |
| `uptime-kuma` | `louislam/uptime-kuma:2.5.12` | `3001` | `kuma-data` volume. |
| `kuma-setup` | `louislam/uptime-kuma:2.5.12` | none | One-shot provisioning; runs before Uptime Kuma. |

Grafana gets a Prometheus datasource with UID `prometheus` and the
`Homelab Monitoring` dashboard. Prometheus scrapes itself and Uptime Kuma's
`/metrics`. Uptime Kuma is seeded by `kuma-setup.sh` and `kuma-monitors.sql`
with Immich and FileBrowser HTTP monitors. See [Monitoring](monitoring.md).

## How a stack is deployed

```mermaid
sequenceDiagram
    participant GH as GitHub Actions
    participant AN as Ansible
    participant VM as Guest
    participant DK as Docker

    GH->>AN: run playbook
    AN->>VM: copy docker/<stack>/ to deploy.path
    AN->>VM: write .env (when required)
    AN->>DK: docker_compose_v2 state=present pull=always
    DK-->>AN: wait for services (where configured)
```

`community.docker.docker_compose_v2` runs on the target host. It pulls images
on every run, recreates changed services, removes orphans, and waits for
health/startup where the playbook sets `wait: true`. The DNS and Cloud Storage
playbooks use a 300-second wait; monitoring does not wait.

## Changing a stack

| Change | Where |
| --- | --- |
| Image tag, port, volume, environment | The stack's `compose.yml`. |
| Service configuration file | The matching directory under `docker/<stack>/`. |
| Rendered `.env` values | The playbook's "Write the ... environment file" task. |
| AdGuard configuration | `ansible/templates/AdGuardHome.yaml.j2`. |
| Traefik routes or backends | `docker/dns/traefik/dynamic.yml`. |
| Prometheus scrape targets | `docker/monitoring/prometheus/prometheus.yml`. |
| Uptime Kuma monitors | `docker/monitoring/kuma-monitors.sql`. |

A change under `docker/**` is detected by the CD workflow and runs the deploy
job even when Terraform and Ansible files are unchanged. Monitoring stack changes
are also listed in the Ansible filter because the monitoring playbook copies
them.

Validate a Compose file before pushing:

```bash
docker compose -f docker/cloud-storage/compose.yml config --quiet
docker compose -f docker/dns/compose.yml config --quiet
docker compose -f docker/monitoring/compose.yml config --quiet
```

## Adding a new stack

1. Create `docker/<stack>/compose.yml` and any configuration files.
2. Add an Ansible playbook that copies the directory to the guest and runs
   `community.docker.docker_compose_v2`.
3. Add the guest to the inventory and the CD deploy job.
4. If the stack needs secrets, add them to `config/secrets.enc.yaml` and render
   a mode-`0600` `.env` from the playbook.

The full host walkthrough is in [Add a VM or LXC](add-host.md).

## Data and permissions

| Path | Owner | Contents |
| --- | --- | --- |
| `/tank/immich` | `root:root` | Immich uploads. |
| `/tank/filebrowser/folder` | `1000:1000` | Files exposed by FileBrowser. |
| `/tank/filebrowser/data` | `1000:1000` | FileBrowser database and config. |
| `dns.data_path/adguard/conf` | `65534:65534` | AdGuard configuration, writable by the container user. |
| `dns.deploy.path` | `access.deploy_user` | DNS stack files and `.env`. |
| `monitoring.deploy.path` | `root` | Monitoring stack files and `.env`. |

Compose volumes (`immich-postgres`, `traefik-acme`, `adguard-work`,
`grafana-data`, `prometheus-data`, `kuma-data`) live under Docker's data root on
each guest. Back them up together with the bind-mounted paths. See
[Operations](operations.md#backups).

## Related

- [Cloud storage](cloud-storage.md)
- [DNS](dns.md)
- [Monitoring](monitoring.md)
- [Ansible](ansible.md)
- [Add a VM or LXC](add-host.md)
