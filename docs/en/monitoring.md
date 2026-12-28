# Monitoring

The `monitoring` LXC runs [Grafana](https://grafana.com/oss/grafana/),
[Prometheus](https://prometheus.io/), and
[Uptime Kuma](https://github.com/louislam/uptime-kuma) in Docker. It is
provisioned so that no browser setup is required: Grafana has a datasource and a
dashboard, Prometheus scrapes the stack, and Uptime Kuma already checks Immich
and FileBrowser.

## Host

| Property | Value |
| --- | --- |
| Type | Unprivileged Debian 12 LXC. |
| ID | `monitoring.id` |
| Address | `monitoring.ip` |
| Size | `monitoring.cpu_cores`, `monitoring.memory_mb`, `monitoring.disk_gb`. |
| Stack path | `monitoring.deploy.path`, default `/opt/monitoring`. |
| Playbook | [`ansible/monitoring.yml`](../../ansible/monitoring.yml). |

Terraform creates the container with `features { nesting = true }` because
Docker needs nested containers. `keyctl` and `fuse` would improve compatibility
but Proxmox only allows those flags for `root@pam`; Docker still runs with
`nesting` only.

The container is reachable as `root` through the Proxmox SSH jump host. Terraform
installs the deployment key and the administrator keys on the root account.

## Services

| Service | Upstream | Port | Purpose |
| --- | --- | --- | --- |
| Grafana | [grafana.com](https://grafana.com/oss/grafana/) | `3000` | Dashboards. |
| Prometheus | [prometheus.io](https://prometheus.io/) | `9090` | Metrics storage and scraping. |
| Uptime Kuma | [github.com/louislam/uptime-kuma](https://github.com/louislam/uptime-kuma) | `3001` | HTTP monitors and status. |
| `kuma-setup` | Same Uptime Kuma image | none | One-shot database provisioning. |

## Grafana

Grafana is provisioned with:

- a Prometheus datasource named `Prometheus` with UID `prometheus`;
- the `Homelab Monitoring` dashboard (`docker/monitoring/grafana/dashboards/monitoring.json`);
- disabled user sign-up.

Login at `https://grafana.<dns.domain>` or `http://<monitoring-ip>:3000`. The admin user is `access.admin_user`.
The password comes from the Ansible variable `monitoring_grafana_admin_password`
and defaults to `admin` when it is not set. The CD workflow does not set it, so
change it before exposing Grafana beyond a trusted network:

- run the playbook locally with
  `-e monitoring_grafana_admin_password='<strong-password>'`, or
- add the value to `config/secrets.enc.yaml` and update the playbook to read it,
  then redeploy.

The dashboard shows:

| Panel | Query | Meaning |
| --- | --- | --- |
| Service Status | `monitor_status` | Up/down per Uptime Kuma monitor. |
| Response Time | `monitor_response_time` | HTTP response time per monitor. |
| Scrape Health | `up` | Prometheus scrape targets. |

## Prometheus

[`docker/monitoring/prometheus/prometheus.yml`](../../docker/monitoring/prometheus/prometheus.yml)
scrapes:

- Prometheus itself at `prometheus:9090`;
- Uptime Kuma at `uptime-kuma:3001/metrics`.

Uptime Kuma re-exposes `monitor_status` and `monitor_response_time`, so
Prometheus does not need direct access to Immich or FileBrowser. The 15-second
global scrape and evaluation intervals are set in the same file.

## Uptime Kuma

The `kuma-setup` service runs before Uptime Kuma and:

1. writes `db-config.json` so Kuma skips its database wizard;
2. starts Kuma briefly so its migrations create `kuma.db`;
3. runs `kuma-monitors.sql`, which disables Kuma's own login and seeds two HTTP
   monitors checked every 60 seconds:

| Monitor | URL |
| --- | --- |
| Immich | `http://<cloud-storage-ip>:2283/api/server/ping` |
| FileBrowser | `http://<cloud-storage-ip>:8080/health` |

`INSERT OR IGNORE` makes reruns idempotent. The setup script replaces
`__CLOUD_STORAGE_IP__` with `cloud_storage.network.ip` from the rendered `.env`.

The status page is available at `https://uptime.<dns.domain>` or
`http://<monitoring-ip>:3001`. Because login is disabled, treat it as an
internal status page. Do not publish it without adding authentication.

### Add a monitor

Add another `INSERT OR IGNORE INTO monitor (...)` statement to
[`docker/monitoring/kuma-monitors.sql`](../../docker/monitoring/kuma-monitors.sql)
and redeploy the monitoring stack. Use a unique monitor name and the same column
list as the existing entries.

## Deployment flow

```mermaid
sequenceDiagram
    participant TF as Terraform
    participant AN as Ansible
    participant DK as Docker

    TF->>TF: create unprivileged LXC with nesting
    AN->>AN: apt packages + docker.io + Compose plugin
    AN->>DK: copy docker/monitoring/ + write .env
    DK->>DK: kuma-setup creates schema and monitors
    DK->>DK: start Grafana, Prometheus, Uptime Kuma
```

The `.env` contains `CLOUD_STORAGE_IP`, `GF_SECURITY_ADMIN_USER`, and
`GF_SECURITY_ADMIN_PASSWORD`.

## Troubleshooting

- **Grafana has no data:** check Prometheus targets at
  `http://<monitoring-ip>:9090/targets`; the `uptime-kuma` target must be up.
- **No monitors in Uptime Kuma:** inspect `docker compose logs kuma-setup` in
  `/opt/monitoring`; the one-shot container must complete successfully.
- **Dashboard missing:** confirm the Grafana provisioning mounts exist and the
  dashboard file is readable.
- **Docker fails to start:** verify the LXC has `nesting` enabled in Proxmox.

More in [Troubleshooting](troubleshooting.md).

## Related

- [Docker](docker.md#monitoring-stack)
- [Configuration](configuration.md#monitoring)
- [Operations](operations.md#backups)
