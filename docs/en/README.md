# Documentation

This is the English documentation for the on-prem DevOps stack. It covers both
how to run the project and how the code works. The two goals are kept separate:
setup pages explain only what you must edit, while the internals pages explain
the implementation.

## Reading paths

| You want to… | Start with |
| --- | --- |
| Set up the homelab from scratch | [Getting started](getting-started.md) → [Configuration](configuration.md) |
| Change a VM, network value, or secret | [Configuration](configuration.md) |
| Understand the repository | [Architecture](architecture.md) |
| Understand the automation | [CI/CD](ci-cd.md) → [Terraform](terraform.md) → [Ansible](ansible.md) → [Docker](docker.md) |
| Add another VM, LXC, or service | [Add a VM or LXC](add-host.md) |
| Use a different cloud image | [Add a VM image](add-image.md) |
| Operate or recover the stack | [Operations](operations.md) → [Troubleshooting](troubleshooting.md) |
| Contribute a change | [Contributing](contributing.md) |

## Setup

| Document | Contents |
| --- | --- |
| [Getting started](getting-started.md) | Prerequisites, first-time setup, first deployment, verification. |
| [Configuration](configuration.md) | Every value in `config/infra.yaml`, the JSON schema, and SOPS secrets. |
| [DNS](dns.md) | Split-horizon DNS, AdGuard Home, Traefik, Cloudflare token, and LAN DNS. |

## Internals

| Document | Contents |
| --- | --- |
| [Architecture](architecture.md) | Components, network flow, repository layout, and design decisions. |
| [CI/CD](ci-cd.md) | Validation and deployment workflows, change detection, and runners. |
| [Terraform](terraform.md) | Providers, VM and LXC resources, cloud-image profiles, and outputs. |
| [Ansible](ansible.md) | Inventory, playbooks, shared patterns, and local execution. |
| [Docker](docker.md) | Compose stacks, service configuration, volumes, and deployment. |

## Components

| Document | Host | Contents |
| --- | --- | --- |
| [Cloud storage](cloud-storage.md) | `cloud-storage` VM | Immich, FileBrowser Quantum, and the storage layout. |
| [DNS and ingress](dns.md) | `dns` VM | AdGuard Home, Traefik, local certificates, and routing. |
| [Monitoring](monitoring.md) | `monitoring` LXC | Grafana, Prometheus, Uptime Kuma, and provisioned dashboards. |

## Guides

| Document | Contents |
| --- | --- |
| [Add a VM or LXC](add-host.md) | Add a host end to end: config, schema, Terraform, Ansible, Docker, and CD. |
| [Add a VM image](add-image.md) | Create a cloud-image profile, switch templates, and use a custom template. |

## Operations

| Document | Contents |
| --- | --- |
| [Operations](operations.md) | Access model, SSH keys, secrets rotation, Terraform state, ZFS, backups, and recovery. |
| [Troubleshooting](troubleshooting.md) | Common deployment, SSH, DNS, and container failures. |
| [Contributing](contributing.md) | Local validation, branch and commit conventions, and documentation standards. |

## Language

English is the default. Translations live in `docs/<language-code>/` with the
same file names; see the [language policy](../README.md#adding-a-language).
The Czech project plan is in [`docs/cs/wbs.md`](../cs/wbs.md).

## Conventions used here

- File paths, commands, and identifiers are written in backticks.
- Links between documents are relative so they work on GitHub and in a local
  Markdown viewer.
- Setup pages describe only values you need to edit. Code pages explain how the
  implementation works and link back to setup where a value must change.
- Values shown in examples come from `config/infra.yaml`; replace them with
  your own addresses and domain.
