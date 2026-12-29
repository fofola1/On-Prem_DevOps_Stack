# Architecture

This page explains how the repository is put together: which components run
where, how a change travels from Git to a host, and which design decisions keep
the setup reproducible. Setup instructions are in
[Getting started](getting-started.md) and [Configuration](configuration.md).

## System overview

```mermaid
flowchart TB
    subgraph GitHub["GitHub"]
        Repo["Repository<br/>code · config · encrypted secrets"]
        CI["CI - Validate"]
        CD["CD - Deploy to Proxmox"]
        State["Cloudflare R2<br/>Terraform state"]
    end

    subgraph Proxmox["Proxmox VE host"]
        Template["Managed cloud template"]
        CS["cloud-storage VM<br/>Immich · FileBrowser"]
        DNS["dns VM<br/>AdGuard Home · Traefik"]
        MON["monitoring LXC<br/>Grafana · Prometheus · Uptime Kuma"]
        PG["playground VM"]
    end

    Repo --> CI
    CI -->|after successful run on main| CD
    CD -->|Terraform| Proxmox
    CD -->|Ansible over SSH| Proxmox
    CD <--> State
    Template -.->|clone| CS
    Template -.->|clone| DNS
    LAN["LAN clients"] -->|DNS :53| DNS
    LAN -->|HTTPS :443| DNS
    DNS -->|proxy :2283 / :8080| CS
    MON -->|health checks| CS
```

Everything is managed from the repository. The Proxmox host and the guests are
not exposed to the public internet; CI reaches them through
[Tailscale](https://tailscale.com/) and uses the Proxmox host as an SSH jump
host.

## Layers

| Layer | Tool | Responsibility | Detailed in |
| --- | --- | --- | --- |
| Infrastructure | [Terraform](https://developer.hashicorp.com/terraform) + [bpg/proxmox](https://registry.terraform.io/providers/bpg/proxmox/latest) | Cloud images, VM and LXC definitions, static networking. | [Terraform](terraform.md) |
| Configuration | [Ansible](https://docs.ansible.com/) + [community.docker](https://docs.ansible.com/ansible/latest/collections/community/docker/) | Users, SSH hardening, DNS, Docker Engine, Compose stacks. | [Ansible](ansible.md) |
| Workloads | [Docker Compose](https://docs.docker.com/compose/) | Immich, FileBrowser, AdGuard, Traefik, Grafana, Prometheus, Uptime Kuma. | [Docker](docker.md) |
| Automation | [GitHub Actions](https://docs.github.com/actions) | Validation, plan/apply, deployment, change detection. | [CI/CD](ci-cd.md) |
| Secrets | [SOPS](https://github.com/getsops/sops) + [age](https://github.com/FiloSottile/age) | One encrypted file, one GitHub secret. | [Configuration](configuration.md#configsecretsencyaml) |

## Hosts

| Host | Type | ID | Address | Runs |
| --- | --- | --- | --- | --- |
| `cloud-storage` | VM, Alpine template | `cloud_storage.id` | `cloud_storage.network.ip` | [Immich](cloud-storage.md#immich), [FileBrowser Quantum](cloud-storage.md#filebrowser-quantum). |
| `playground` | VM, existing Debian template | `playground.id` | `playground.ip` | Scratch environment; Docker only. |
| `monitoring` | Unprivileged LXC, Debian 12 | `monitoring.id` | `monitoring.ip` | [Grafana, Prometheus, Uptime Kuma](monitoring.md). |
| `dns` | VM, Alpine template | `dns.id` | `dns.ip` | [AdGuard Home and Traefik](dns.md). |

Addresses and IDs are values in `config/infra.yaml`, so the table above shows
the key rather than a hard-coded address. The defaults in the repository use
`10.10.10.31` for cloud storage, `10.10.10.33` for DNS, `10.10.10.39` for
playground, and `10.10.10.40` for monitoring.

## Request flow

### Local HTTPS

1. A LAN client uses the DNS VM as its resolver.
2. [AdGuard Home](https://github.com/AdguardTeam/AdGuardHome) rewrites
   `dns.domain` and `*.dns.domain` to the DNS VM address.
3. [Traefik](https://traefik.io/traefik/) terminates TLS with a wildcard
   certificate from [Let's Encrypt](https://letsencrypt.org/) and routes the
   request to the Cloud Storage VM.
4. The Compose stack serves the request on the target port.

The split-horizon design is described in [DNS](dns.md). Public access is not
implemented; the DNS page documents the planned Cloudflare Tunnel path.

### A code change

```mermaid
sequenceDiagram
    participant Dev as Developer
    participant GH as GitHub Actions
    participant TF as Terraform
    participant PX as Proxmox
    participant AN as Ansible
    participant DK as Docker

    Dev->>GH: push / pull request
    GH->>GH: CI validation
    GH->>TF: plan (after CI on main or manual run)
    TF-->>GH: encrypted plan artifact
    GH->>TF: apply reviewed plan
    TF->>PX: create or update VMs / LXC
    GH->>AN: run playbooks
    AN->>PX: configure guests over SSH
    AN->>DK: copy stacks and reconcile Compose
```

Change detection decides which stages run. A Terraform or `config/` change
runs plan and apply; an Ansible or Docker change skips Terraform and runs the
deploy job; a Docker-only change still goes through Ansible because Ansible is
what copies and reconciles the stacks. See [CI/CD](ci-cd.md).

## Repository layout

| Path | Responsibility |
| --- | --- |
| `.github/workflows/ci.yml` | Reusable validation checks, run on pushes to `main` and called for pull requests. |
| `.github/workflows/ci-pr.yml` | Pull request caller for validation checks and Proxmox host preflight. |
| `.github/workflows/deploy.yml` | Change detection, Terraform plan/apply, Ansible deploy. |
| `.github/actions/` | Composite actions: secrets, Proxmox connection, Ansible toolchain. |
| `.github/versions.env` | Pinned tool versions for CI and CD. |
| `terraform/` | Provider, state backend, VM/LXC resources, image profiles. |
| `ansible/inventory/proxmox.yml` | Host groups; addresses resolved from `config/infra.yaml`. |
| `ansible/*.yml` | One playbook per host role. |
| `ansible/templates/AdGuardHome.yaml.j2` | AdGuard configuration rendered on the DNS VM. |
| `docker/cloud-storage/` | Immich and FileBrowser stack. |
| `docker/dns/` | AdGuard Home and Traefik stack. |
| `docker/monitoring/` | Grafana, Prometheus, and Uptime Kuma stack. |
| `config/infra.yaml` | Committed infrastructure values. |
| `config/infra.schema.json` | JSON Schema enforced by CI. |
| `config/secrets.enc.yaml` | SOPS-encrypted credentials. |
| `config/ssh/admin/` | Committed administrator public keys. |
| `config/ssh/known_hosts` | Pinned Proxmox host key. |
| `scripts/` | Bootstrap, host-key, state-reporting, and validation helpers. |
| `prepare-proxmox.sh` | Interactive host setup and reruns (root or admin over SSH). |
| `prepare-proxmox-remote.sh` | Host-side setup executed over SSH. |
| `docs/` | Documentation; English under `docs/en/`. |

## Design decisions

### One committed source of truth

Physical values (node, addresses, sizes, access users) are committed in
`config/infra.yaml`. GitHub variables only hold workflow-specific values.
Terraform reads the file with `yamldecode()` and Ansible loads it through the
inventory. CI validates the file against a JSON Schema, so a typo is caught
before a deployment.

### Secrets never live in workflow YAML

All credentials are in one SOPS file. Terraform decrypts it with the
`carlpett/sops` provider, Ansible uses the `community.sops.sops` lookup, and the
`load-secrets` action exports the values that the workflows need. Only
`SOPS_AGE_KEY` is stored in GitHub.

### The reviewed plan is the applied plan

The plan job encrypts `tfplan` with age and uploads only the encrypted artifact.
The apply job decrypts and applies exactly that plan. A plaintext plan never
leaves a runner.

### Host keys are pinned

The Proxmox host key is committed and its fingerprint is encrypted in the SOPS
file. The connection action fails closed if the key does not match. Guest host
keys are discovered through the authenticated Proxmox jump host.

### Images are profiles, not binaries

Cloud images are large binary artifacts and are not stored in Git. Each image is
described by a small YAML profile in `terraform/templates/` with its URL,
checksum, and template VMID. Terraform downloads and verifies the selected
profile. Adding an image does not require a workflow change. See
[Add a VM image](add-image.md).

### Static addresses, explicit DNS

Every guest gets a static address. Because cloud-init cannot learn DNS from
DHCP, Terraform configures resolvers explicitly and Ansible writes
`/etc/resolv.conf`. The DNS VM uses public resolvers so a broken AdGuard
configuration cannot take its own DNS down.

## Related

- [CI/CD](ci-cd.md) for the pipeline internals.
- [Terraform](terraform.md), [Ansible](ansible.md), and [Docker](docker.md) for
  each layer.
- [Operations](operations.md) for access, state, and recovery.
