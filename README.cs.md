# On-Prem DevOps Stack

**Jazyk / Language:** [English](README.md) · Čeština

[![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)
[![CI](https://github.com/fofola1/On-Prem_DevOps_Stack/actions/workflows/ci.yml/badge.svg?branch=main)](https://github.com/fofola1/On-Prem_DevOps_Stack/actions/workflows/ci.yml)
[![CD](https://github.com/fofola1/On-Prem_DevOps_Stack/actions/workflows/deploy.yml/badge.svg?branch=main)](https://github.com/fofola1/On-Prem_DevOps_Stack/actions/workflows/deploy.yml)
[![Terraform](https://img.shields.io/badge/Terraform-1.13.3-7B42BC?logo=terraform&logoColor=white)](https://developer.hashicorp.com/terraform)
[![Ansible](https://img.shields.io/badge/Ansible-10.7.0-EE0000?logo=ansible&logoColor=white)](https://docs.ansible.com/)
[![Alpine Linux](https://img.shields.io/badge/Alpine_Linux-3.24-0D597F?logo=alpinelinux&logoColor=white)](https://alpinelinux.org/)
[![Docker Compose](https://img.shields.io/badge/Docker_Compose-v2-2496ED?logo=docker&logoColor=white)](https://docs.docker.com/compose/)
[![Proxmox VE](https://img.shields.io/badge/Proxmox_VE-self--hosted-E57000?logo=proxmox&logoColor=white)](https://www.proxmox.com/en/proxmox-virtual-environment/overview)

Infrastruktura jako kód pro malý Proxmox homelab: [Terraform](https://developer.hashicorp.com/terraform)
provisionuje VM a LXC, [Ansible](https://docs.ansible.com/) je konfiguruje a
[GitHub Actions](https://docs.github.com/actions) nasazují workloady v
[Docker Compose](https://docs.docker.com/compose/). Hodnoty infrastruktury jsou
commitované v Gitu, tajné hodnoty jsou v repozitáři šifrované a Terraform state
žije v privátním objektovém úložišti. Hostitelé nemusí být dostupní z veřejného
internetu.

## Co běží

| Služba | Hostitel | Přístup | Účel |
| --- | --- | --- | --- |
| [Immich](https://immich.app/) | VM `cloud-storage` | `:2283` | Self-hosted knihovna fotek a videí. |
| [FileBrowser Quantum](https://github.com/gtsteffaniak/filebrowser) | VM `cloud-storage` | `:8080` | Webový správce souborů pro sdílené úložiště. |
| [AdGuard Home](https://github.com/AdguardTeam/AdGuardHome) | VM `dns` | `:53`, `:3000` | Split-horizon DNS a lokální blokování reklam. |
| [Traefik](https://traefik.io/traefik/) | VM `dns` | `:80`, `:443` | Lokální ukončení TLS a reverzní proxy. |
| [Grafana](https://grafana.com/oss/grafana/) | LXC `monitoring` | `:3000` | Dashboardy pro homelab. |
| [Prometheus](https://prometheus.io/) | LXC `monitoring` | `:9090` | Sběr metrik. |
| [Uptime Kuma](https://github.com/louislam/uptime-kuma) | LXC `monitoring` | `:3001` | Kontrola dostupnosti služeb. |

K dispozici je Debian VM `playground` pro experimenty. Podrobnosti o hostitelích
a nastavení najdete v [dokumentaci komponent](docs/cs/README.md#komponenty).

## Jak do sebe zapadají

```mermaid
flowchart LR
    GH["GitHub Actions"] -->|Tailscale + SSH| PX["Proxmox VE"]
    PX --> CS["cloud-storage VM<br/>Immich · FileBrowser"]
    PX --> DNS["dns VM<br/>AdGuard Home · Traefik"]
    PX --> MON["monitoring LXC<br/>Grafana · Prometheus · Uptime Kuma"]
    PX --> PG["playground VM"]
    LAN["LAN clients"] -->|DNS + HTTPS| DNS
    DNS -->|reverse proxy| CS
```

[SOPS](https://github.com/getsops/sops) a [age](https://github.com/FiloSottile/age)
drží přihlašovací údaje v repozitáři šifrované, zatímco Terraform state je v
privátním bucketu [Cloudflare R2](https://developers.cloudflare.com/r2/). Celý
obrázek najdete v [Architektuře](docs/cs/architecture.md).

## Rychlý start

1. Přečtěte si [předpoklady](docs/cs/getting-started.md#předpoklady) a vložte
   veřejný SSH klíč správce do `config/ssh/admin/`.
2. Zkopírujte `report-proxmox-state.conf.example` na
   `report-proxmox-state.conf` a vyplňte přihlašovací údaje.
3. Spusťte `./prepare-proxmox.sh`, commitněte `config/secrets.enc.yaml` a
   pushněte.
4. Spusťte workflow **CD - Deploy to Proxmox** se zapnutým `force_deploy`.

Celý postup je v [Začínáme](docs/cs/getting-started.md).

## Dokumentace

| Dokument | Obsah |
| --- | --- |
| [Index dokumentace](docs/cs/README.md) | Cesty pro čtení a úplný obsah. |
| [Začínáme](docs/cs/getting-started.md) | Předpoklady, první nastavení a první nasazení. |
| [Konfigurace](docs/cs/configuration.md) | `config/infra.yaml`, schema a tajné hodnoty. |
| [Architektura](docs/cs/architecture.md) | Komponenty, uspořádání repozitáře a návrhová rozhodnutí. |
| [CI/CD](docs/cs/ci-cd.md) | Workflow, detekce změn, runnery a postup nasazení. |
| [Terraform](docs/cs/terraform.md) | Definice VM/LXC, šablony a state. |
| [Ansible](docs/cs/ansible.md) | Inventory, playbooky a jejich spuštění. |
| [Docker](docs/cs/docker.md) | Compose stacky, porty, volumes a data. |
| [Cloud storage](docs/cs/cloud-storage.md) | Immich, FileBrowser Quantum a uspořádání úložiště. |
| [DNS a ingress](docs/cs/dns.md) | AdGuard Home, Traefik a split-horizon DNS. |
| [Monitoring](docs/cs/monitoring.md) | Grafana, Prometheus, Uptime Kuma a dashboardy. |
| [Přidání VM nebo LXC](docs/cs/add-host.md) | Návod od začátku do konce pro nového hostitele. |
| [Přidání obrazu VM](docs/cs/add-image.md) | Nové profily cloudových obrazů a šablony. |
| [Provoz](docs/cs/operations.md) | Přístup, rotace tajných hodnot, state a obnova. |
| [Odstraňování problémů](docs/cs/troubleshooting.md) | Běžné chyby a diagnostika. |
| [Přispívání](docs/cs/contributing.md) | Lokální validace a standardy dokumentace. |

Angličtina je výchozí jazyk. Překlady jsou pod `docs/<language-code>/`; viz
[jazyková pravidla](docs/README.md). Anglické README je v
[`README.md`](README.md).

## Uspořádání repozitáře

| Cesta | Účel |
| --- | --- |
| `.github/` | Workflow CI/CD, složené akce a připnuté verze nástrojů. |
| `terraform/` | Proxmox prostředky a profily cloudových obrazů. |
| `ansible/` | Inventory, playbooky a šablona AdGuardu. |
| `docker/` | Compose stacky pro `cloud-storage`, `dns` a `monitoring`. |
| `config/` | Commitované hodnoty infrastruktury, šifrované tajné hodnoty a klíče správců. |
| `scripts/` | Pomocné skripty pro bootstrap, host klíče, report stavu a validaci. |
| `docs/` | Dokumentace; angličtina v `docs/en/`, čeština v `docs/cs/`. |

## Licence

[MIT](LICENSE) © 2026 Filip Řeháček.
