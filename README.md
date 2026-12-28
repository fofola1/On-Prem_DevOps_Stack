# On-Prem DevOps Stack

**Language / Jazyk:** English · [Čeština](README.cs.md)

[![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)
[![CI](https://github.com/fofola1/On-Prem_DevOps_Stack/actions/workflows/ci.yml/badge.svg?branch=main)](https://github.com/fofola1/On-Prem_DevOps_Stack/actions/workflows/ci.yml)
[![CD](https://github.com/fofola1/On-Prem_DevOps_Stack/actions/workflows/deploy.yml/badge.svg?branch=main)](https://github.com/fofola1/On-Prem_DevOps_Stack/actions/workflows/deploy.yml)
[![Terraform](https://img.shields.io/badge/Terraform-1.13.3-7B42BC?logo=terraform&logoColor=white)](https://developer.hashicorp.com/terraform)
[![Ansible](https://img.shields.io/badge/Ansible-10.7.0-EE0000?logo=ansible&logoColor=white)](https://docs.ansible.com/)
[![Alpine Linux](https://img.shields.io/badge/Alpine_Linux-3.24-0D597F?logo=alpinelinux&logoColor=white)](https://alpinelinux.org/)
[![Docker Compose](https://img.shields.io/badge/Docker_Compose-v2-2496ED?logo=docker&logoColor=white)](https://docs.docker.com/compose/)
[![Proxmox VE](https://img.shields.io/badge/Proxmox_VE-self--hosted-E57000?logo=proxmox&logoColor=white)](https://www.proxmox.com/en/proxmox-virtual-environment/overview)

Infrastructure-as-code for a small Proxmox homelab: [Terraform](https://developer.hashicorp.com/terraform)
provisions the VMs and LXC, [Ansible](https://docs.ansible.com/) configures them, and
[GitHub Actions](https://docs.github.com/actions) deploys the [Docker Compose](https://docs.docker.com/compose/)
workloads. Infrastructure values are committed in Git, secrets are encrypted in the repository, and Terraform state lives in private object storage. The hosts never need to be reachable from the public internet.

## What runs

| Service | Host | Access | Purpose |
| --- | --- | --- | --- |
| [Immich](https://immich.app/) | `cloud-storage` VM | `:2283` | Self-hosted photo and video library. |
| [FileBrowser Quantum](https://github.com/gtsteffaniak/filebrowser) | `cloud-storage` VM | `:8080` | Web file manager for the shared storage. |
| [AdGuard Home](https://github.com/AdguardTeam/AdGuardHome) | `dns` VM | `:53`, `:3000` | Split-horizon DNS and local ad blocking. |
| [Traefik](https://traefik.io/traefik/) | `dns` VM | `:80`, `:443` | Local TLS termination and reverse proxy. |
| [Grafana](https://grafana.com/oss/grafana/) | `monitoring` LXC | `:3000` | Dashboards for the homelab. |
| [Prometheus](https://prometheus.io/) | `monitoring` LXC | `:9090` | Metrics collection. |
| [Uptime Kuma](https://github.com/louislam/uptime-kuma) | `monitoring` LXC | `:3001` | Service availability checks. |

A `playground` Debian VM is available for experiments. See the
[component documentation](docs/en/README.md#components) for host details and setup.

## How it fits together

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

[SOPS](https://github.com/getsops/sops) and [age](https://github.com/FiloSottile/age) keep credentials encrypted in
the repository, while the Terraform state lives in a private [Cloudflare R2](https://developers.cloudflare.com/r2/)
bucket. See [Architecture](docs/en/architecture.md) for the full picture.

## Quick start

1. Read the [prerequisites](docs/en/getting-started.md#prerequisites) and put an administrator SSH public key in
   `config/ssh/admin/`.
2. Copy `report-proxmox-state.conf.example` to `report-proxmox-state.conf` and fill in the credentials.
3. Run `./prepare-proxmox.sh`, commit `config/secrets.enc.yaml`, and push.
4. Trigger the **CD - Deploy to Proxmox** workflow with `force_deploy` enabled.

The complete walkthrough is in [Getting started](docs/en/getting-started.md).

## Documentation

| Document | What it covers |
| --- | --- |
| [Documentation index](docs/en/README.md) | Reading paths and the full table of contents. |
| [Getting started](docs/en/getting-started.md) | Prerequisites, first-time setup, first deployment. |
| [Configuration](docs/en/configuration.md) | `config/infra.yaml`, the schema, and secrets. |
| [Architecture](docs/en/architecture.md) | Components, repository layout, and design decisions. |
| [CI/CD](docs/en/ci-cd.md) | Workflows, change detection, runners, and deployment flow. |
| [Terraform](docs/en/terraform.md) | VM/LXC definitions, templates, and state. |
| [Ansible](docs/en/ansible.md) | Inventory, playbooks, and how to run them. |
| [Docker](docs/en/docker.md) | Compose stacks, ports, volumes, and data. |
| [Cloud storage](docs/en/cloud-storage.md) | Immich, FileBrowser Quantum, and storage layout. |
| [DNS and ingress](docs/en/dns.md) | AdGuard Home, Traefik, and split-horizon DNS. |
| [Monitoring](docs/en/monitoring.md) | Grafana, Prometheus, Uptime Kuma, and dashboards. |
| [Add a VM or LXC](docs/en/add-host.md) | End-to-end guide for a new host. |
| [Add a VM image](docs/en/add-image.md) | New cloud-image profiles and templates. |
| [Operations](docs/en/operations.md) | Access, secrets rotation, state, and recovery. |
| [Troubleshooting](docs/en/troubleshooting.md) | Common failures and diagnostics. |
| [Contributing](docs/en/contributing.md) | Local validation and documentation standards. |

English is the default language. Translations live under `docs/<language-code>/`; see the
[language policy](docs/README.md).

## Repository layout

| Path | Purpose |
| --- | --- |
| `.github/` | CI/CD workflows, composite actions, and pinned tool versions. |
| `terraform/` | Proxmox resources and cloud-image profiles. |
| `ansible/` | Inventory, playbooks, and the AdGuard template. |
| `docker/` | Compose stacks for `cloud-storage`, `dns`, and `monitoring`. |
| `config/` | Committed infrastructure values, encrypted secrets, and admin keys. |
| `scripts/` | Bootstrap, host-key, state-reporting, and validation helpers. |
| `docs/` | Documentation; English under `docs/en/`, Czech under `docs/cs/`. |

## License

[MIT](LICENSE) © 2026 Filip Řeháček.
