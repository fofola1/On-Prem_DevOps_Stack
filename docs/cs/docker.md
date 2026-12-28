# Docker

**Jazyk / Language:** [English](../en/docker.md) · Čeština

Workloady běží jako Docker Compose stacky. Ansible zkopíruje každý stack na
jeho hostitele, v případě potřeby vyrenderuje soubor prostředí a sladí ho pomocí
`community.docker.docker_compose_v2`. Žádný samostatný skript pro nasazení
Dockeru neexistuje.

## Stacky

| Stack | Hostitel | Deploy cesta | Služby |
| --- | --- | --- | --- |
| [`docker/cloud-storage/`](../../docker/cloud-storage/) | VM `cloud-storage` | `cloud_storage.deploy.path` | Immich, Valkey, PostgreSQL, FileBrowser Quantum. |
| [`docker/dns/`](../../docker/dns/) | VM `dns` | `dns.deploy.path` | Traefik, AdGuard Home. |
| [`docker/monitoring/`](../../docker/monitoring/) | LXC `monitoring` | `monitoring.deploy.path` | Grafana, Prometheus, Uptime Kuma, jednorázové nastavení Kuma. |

## Stack Cloud Storage

[`docker/cloud-storage/compose.yml`](../../docker/cloud-storage/compose.yml)
spouští:

| Služba | Image | Port | Data |
| --- | --- | --- | --- |
| `immich-server` | `ghcr.io/immich-app/immich-server:release` | `2283` | `/tank/immich` → `/usr/src/app/upload`. |
| `redis` | `docker.io/valkey/valkey:9` | interní | Compose volume. |
| `database` | `ghcr.io/immich-app/postgres:18-vectorchord0.5.3-pgvector0.8.1` | interní | volume `immich-postgres`. |
| `filebrowser` | `ghcr.io/gtsteffaniak/filebrowser:stable` | `8080` → `80` | `/tank/filebrowser/folder`, `/tank/filebrowser/data`. |

Immich čeká na Valkey a PostgreSQL. Jeho databázové přihlašovací údaje jsou
nastavené v Compose souboru pro samostatný homelab; pokud stack vystavíte mimo
důvěryhodnou síť, změňte je na jednom místě. Data aplikace jsou na
`/tank/immich`, což je virtiofs mount z Proxmox ZFS poolu, pokud není
`storage.virtiofs_shares` vypnuté.

FileBrowser běží jako UID/GID `1000`. Ansible playbook vytvoří
`/tank/filebrowser/data/config.yaml`, pokud chybí, a nastaví vlastnictví
připojených cest. Konfigurace mapuje `/folder` jako jediný zdroj.

Hostitele a první přihlášení popisuje [Cloud storage](cloud-storage.md).

## DNS stack

[`docker/dns/compose.yml`](../../docker/dns/compose.yml) spouští:

| Služba | Image | Porty | Konfigurace |
| --- | --- | --- | --- |
| `traefik` | `traefik:v3.8.0` | `80`, `443` | `traefik/traefik.yml`, `traefik/dynamic.yml`, volume `traefik-acme`. |
| `adguardhome` | `adguard/adguardhome:v1.0.0` | `53/tcp`, `53/udp`, `3000` | `${DNS_DATA_PATH}/adguard/conf`, volume `adguard-work`. |

Traefik čte Cloudflare token z `CF_DNS_API_TOKEN` a exportuje ho také jako
`CLOUDFLARE_DNS_API_TOKEN`, což je název, který očekává jeho Cloudflare DNS-01
provider. Ansible zapíše `.env` s právy `0600`.

Konfiguraci AdGuardu renderuje Ansible do
`dns.data_path/adguard/conf/AdGuardHome.yaml`, mimo adresář stacku, takže
zkopírování stacku ji nemůže smazat. Šablona je
[`ansible/templates/AdGuardHome.yaml.j2`](../../ansible/templates/AdGuardHome.yaml.j2).

Traefik routery a backendy jsou v
[`docker/dns/traefik/dynamic.yml`](../../docker/dns/traefik/dynamic.yml). Odkazují
na adresu Cloud Storage VM; doména a wildcard certifikát jsou v
`traefik.yml`. Pokud změníte `dns.domain`, aktualizujte oba Traefik soubory a
šablonu AdGuardu. Viz [DNS](dns.md).

## Monitoring stack

[`docker/monitoring/compose.yml`](../../docker/monitoring/compose.yml) spouští:

| Služba | Image | Port | Data |
| --- | --- | --- | --- |
| `grafana` | `grafana/grafana:11.6.0` | `3000` | volume `grafana-data`, předpřipravený datasource a dashboard. |
| `prometheus` | `prom/prometheus:v3` | `9090` | volume `prometheus-data`, `prometheus/prometheus.yml`. |
| `uptime-kuma` | `louislam/uptime-kuma:2.5.12` | `3001` | volume `kuma-data`. |
| `kuma-setup` | `louislam/uptime-kuma:2.5.12` | žádný | Jednorázové nastavení; běží před Uptime Kuma. |

Grafana dostane Prometheus datasource s UID `prometheus` a dashboard
`Homelab Monitoring`. Prometheus scrapuje sám sebe a `/metrics` Uptime Kuma.
Uptime Kuma je předplněná pomocí `kuma-setup.sh` a `kuma-monitors.sql` s HTTP
monitory Immich a FileBrowser. Viz [Monitoring](monitoring.md).

## Jak se stack nasazuje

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

`community.docker.docker_compose_v2` běží na cílovém hostiteli. Při každém
spuštění stahuje image, znovu vytváří změněné služby, odstraňuje orphan
kontejnery a čeká na health/startup tam, kde playbook nastaví `wait: true`.
DNS a Cloud Storage playbooky čekají 300 sekund; monitoring nečeká.

## Změna stacku

| Změna | Kde |
| --- | --- |
| Image tag, port, volume, prostředí | `compose.yml` daného stacku. |
| Konfigurační soubor služby | Odpovídající adresář pod `docker/<stack>/`. |
| Renderované hodnoty `.env` | Úloha playbooku „Write the ... environment file“. |
| Konfigurace AdGuardu | `ansible/templates/AdGuardHome.yaml.j2`. |
| Traefik routy nebo backendy | `docker/dns/traefik/dynamic.yml`. |
| Scrape cíle Promethea | `docker/monitoring/prometheus/prometheus.yml`. |
| Monitory Uptime Kuma | `docker/monitoring/kuma-monitors.sql`. |

Změnu pod `docker/**` detekuje CD workflow a spustí deploy job i tehdy, když se
Terraform a Ansible soubory nezměnily. Změny monitoring stacku jsou uvedené i
ve filtru Ansible, protože je monitoring playbook kopíruje.

Před pushem ověřte Compose soubor:

```bash
docker compose -f docker/cloud-storage/compose.yml config --quiet
docker compose -f docker/dns/compose.yml config --quiet
docker compose -f docker/monitoring/compose.yml config --quiet
```

## Přidání nového stacku

1. Vytvořte `docker/<stack>/compose.yml` a případné konfigurační soubory.
2. Přidejte Ansible playbook, který adresář zkopíruje na guesta a spustí
   `community.docker.docker_compose_v2`.
3. Přidejte guesta do inventory a do CD deploy jobu.
4. Pokud stack potřebuje tajné hodnoty, přidejte je do
   `config/secrets.enc.yaml` a vyrenderujte `.env` s právy `0600` z playbooku.

Celý postup pro nového hostitele je v
[Přidání VM nebo LXC](add-host.md).

## Data a oprávnění

| Cesta | Vlastník | Obsah |
| --- | --- | --- |
| `/tank/immich` | `root:root` | Nahrávky Immich. |
| `/tank/filebrowser/folder` | `1000:1000` | Soubory vystavené FileBrowserem. |
| `/tank/filebrowser/data` | `1000:1000` | Databáze a konfigurace FileBrowseru. |
| `dns.data_path/adguard/conf` | `65534:65534` | Konfigurace AdGuardu, zapisovatelná uživatelem kontejneru. |
| `dns.deploy.path` | `access.deploy_user` | Soubory DNS stacku a `.env`. |
| `monitoring.deploy.path` | `root` | Soubory monitoring stacku a `.env`. |

Compose volumes (`immich-postgres`, `traefik-acme`, `adguard-work`,
`grafana-data`, `prometheus-data`, `kuma-data`) jsou pod Docker data rootem na
každém guestu. Zálohujte je společně s bind mountovanými cestami. Viz
[Provoz](operations.md#zálohy).

## Související

- [Cloud storage](cloud-storage.md)
- [DNS](dns.md)
- [Monitoring](monitoring.md)
- [Ansible](ansible.md)
- [Přidání VM nebo LXC](add-host.md)
