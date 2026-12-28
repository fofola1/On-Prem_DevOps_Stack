# Monitoring

**Jazyk / Language:** [English](../en/monitoring.md) · Čeština

LXC `monitoring` provozuje v Dockeru [Grafanu](https://grafana.com/oss/grafana/),
[Prometheus](https://prometheus.io/) a
[Uptime Kuma](https://github.com/louislam/uptime-kuma). Je provisionovaný tak,
aby nebylo potřeba nastavovat nic v prohlížeči: Grafana má datasource a
dashboard, Prometheus scrapuje stack a Uptime Kuma už kontroluje Immich a
FileBrowser.

## Hostitel

| Vlastnost | Hodnota |
| --- | --- |
| Typ | Neprivilegovaný Debian 12 LXC. |
| ID | `monitoring.id` |
| Adresa | `monitoring.ip` |
| Velikost | `monitoring.cpu_cores`, `monitoring.memory_mb`, `monitoring.disk_gb`. |
| Cesta stacku | `monitoring.deploy.path`, výchozí `/opt/monitoring`. |
| Playbook | [`ansible/monitoring.yml`](../../ansible/monitoring.yml). |

Terraform vytváří kontejner s `features { nesting = true }`, protože Docker
potřebuje vnořené kontejnery. `keyctl` a `fuse` by zlepšily kompatibilitu, ale
Proxmox tyto příznaky povoluje jen pro `root@pam`; Docker funguje i jen s
`nesting`.

Kontejner je dostupný jako `root` přes Proxmox SSH jump host. Terraform
nainstaluje klíč pro nasazení a klíče správců na účet root.

## Služby

| Služba | Upstream | Port | Účel |
| --- | --- | --- | --- |
| Grafana | [grafana.com](https://grafana.com/oss/grafana/) | `3000` | Dashboardy. |
| Prometheus | [prometheus.io](https://prometheus.io/) | `9090` | Ukládání metrik a scraping. |
| Uptime Kuma | [github.com/louislam/uptime-kuma](https://github.com/louislam/uptime-kuma) | `3001` | HTTP monitory a stav. |
| `kuma-setup` | Stejný image Uptime Kuma | žádný | Jednorázové provisionování databáze. |

## Grafana

Grafana je provisionovaná s:

- Prometheus datasource s názvem `Prometheus` a UID `prometheus`;
- dashboardem `Homelab Monitoring`
  (`docker/monitoring/grafana/dashboards/monitoring.json`);
- vypnutou registrací uživatelů.

Přihlaste se na `https://grafana.<dns.domain>` nebo `http://<monitoring-ip>:3000`. Admin uživatel je
`access.admin_user`. Heslo pochází z Ansible proměnné
`monitoring_grafana_admin_password` a pokud není nastavená, výchozí je `admin`.
CD workflow ji nenastavuje, takže ji změňte, než Grafanu vystavíte mimo
důvěryhodnou síť:

- spusťte playbook lokálně s
  `-e monitoring_grafana_admin_password='<silné-heslo>'`, nebo
- přidejte hodnotu do `config/secrets.enc.yaml` a upravte playbook, aby ji četl,
  pak znovu nasaďte.

Dashboard zobrazuje:

| Panel | Dotaz | Význam |
| --- | --- | --- |
| Service Status | `monitor_status` | Up/down pro každý monitor Uptime Kuma. |
| Response Time | `monitor_response_time` | Doba odezvy HTTP pro každý monitor. |
| Scrape Health | `up` | Scrape cíle Promethea. |

## Prometheus

[`docker/monitoring/prometheus/prometheus.yml`](../../docker/monitoring/prometheus/prometheus.yml)
scrapuje:

- Prometheus sám na `prometheus:9090`;
- Uptime Kuma na `uptime-kuma:3001/metrics`.

Uptime Kuma znovu vystavuje `monitor_status` a `monitor_response_time`, takže
Prometheus nepotřebuje přímý přístup k Immich nebo FileBrowseru. Globální
interval scrape a vyhodnocení 15 sekund je nastavený ve stejném souboru.

## Uptime Kuma

Služba `kuma-setup` běží před Uptime Kuma a:

1. zapíše `db-config.json`, aby Kuma přeskočila průvodce databází;
2. krátce spustí Kumu, aby její migrace vytvořily `kuma.db`;
3. spustí `kuma-monitors.sql`, které vypne přihlašování Kumy a předvyplní dva
   HTTP monitory kontrolované každých 60 sekund:

| Monitor | URL |
| --- | --- |
| Immich | `http://<cloud-storage-ip>:2283/api/server/ping` |
| FileBrowser | `http://<cloud-storage-ip>:8080/health` |

`INSERT OR IGNORE` dělá opakovaná spuštění idempotentními. Setup skript nahradí
`__CLOUD_STORAGE_IP__` adresou `cloud_storage.network.ip` z renderovaného
`.env`.

Stavová stránka je dostupná na `https://uptime.<dns.domain>` nebo
`http://<monitoring-ip>:3001`. Protože je přihlašování vypnuté, berte ji jako
interní stavovou stránku. Nezveřejňujte ji bez přidání autentizace.

### Přidání monitoru

Přidejte další `INSERT OR IGNORE INTO monitor (...)` příkaz do
[`docker/monitoring/kuma-monitors.sql`](../../docker/monitoring/kuma-monitors.sql)
a znovu nasaďte monitoring stack. Použijte unikátní název monitoru a stejný
seznam sloupců jako stávající záznamy.

## Postup nasazení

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

`.env` obsahuje `CLOUD_STORAGE_IP`, `GF_SECURITY_ADMIN_USER` a
`GF_SECURITY_ADMIN_PASSWORD`.

## Odstraňování problémů

- **Grafana nemá data:** zkontrolujte cíle Promethea na
  `http://<monitoring-ip>:9090/targets`; cíl `uptime-kuma` musí být up.
- **Uptime Kuma nemá monitory:** zkontrolujte
  `docker compose logs kuma-setup` v `/opt/monitoring`; jednorázový kontejner
  musí úspěšně doběhnout.
- **Chybí dashboard:** potvrďte, že existují provisioning mounty Grafanay a
  soubor dashboardu je čitelný.
- **Docker se nespustí:** ověřte, že LXC má v Proxmoxu zapnutý `nesting`.

Více v [Odstraňování problémů](troubleshooting.md).

## Související

- [Docker](docker.md#monitoring-stack)
- [Konfigurace](configuration.md#monitoring)
- [Provoz](operations.md#zálohy)
