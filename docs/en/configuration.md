# Configuration

All non-secret infrastructure values live in one committed file,
[`config/infra.yaml`](../../config/infra.yaml). Credentials live in the
SOPS-encrypted [`config/secrets.enc.yaml`](../../config/secrets.enc.yaml). This page
is the field reference for both files and explains what to edit; it does not
describe how Terraform or Ansible consume the values.

## `config/infra.yaml`

The file is validated in CI against
[`config/infra.schema.json`](../../config/infra.schema.json), so a missing required
key or a wrong type fails the pull request before a deployment.

Validate locally:

```bash
python -m pip install check-jsonschema
check-jsonschema --schemafile config/infra.schema.json config/infra.yaml
```

### `access`

| Key | Type | Purpose |
| --- | --- | --- |
| `admin_user` | string | Human administrator account on the Proxmox host and every guest. Gets sudo and the keys from `admin_authorized_keys_dir`. |
| `admin_authorized_keys_dir` | string | Directory with one or more `*.pub` administrator keys. Default `config/ssh/admin`. |
| `deploy_user` | string | Automation account. On the Proxmox host it has no sudo and is used as an SSH jump host. On the VMs it has passwordless sudo and the Docker group. |
| `deploy_api_user` | string | Proxmox API user (without `@pve`) used by the setup script and Terraform. Must not be `root`. |

The administrator and deployment users must be different.

### `proxmox`

| Key | Type | Purpose |
| --- | --- | --- |
| `node` | string | Proxmox node name, as shown in the Proxmox UI (`pve` node name). |
| `host` | string | Address used by Terraform and as the Ansible jump host. This is normally the node's Tailscale address so CI can reach it without exposing the API. |
| `zfs.raid_level` | enum | `raidz1`, `raidz2`, `mirror`, or `none`. `none` creates a single-device pool without redundancy. |
| `zfs.drives` | list | Whole block devices such as `/dev/sdc`. The setup script wipes them to create the pool; reruns add and wipe only drives not already in the pool. Leave the list empty to skip the data pool. |

`zfs` is optional. On a single-disk server where Proxmox and the data share a
disk, remove `zfs` or set `drives: []`.

### `cloud_storage`

| Key | Type | Purpose |
| --- | --- | --- |
| `template` | string | Cloud-image profile name from `terraform/templates/` without `.yaml`. Default `alpine-324`. |
| `bootstrap_user` | string | Image's default user with passwordless `doas`. Used to create and rotate the deployment account; Ansible locks it and removes its keys after each bootstrap. For Alpine this is `alpine`. |
| `id` | integer | Proxmox VM ID. |
| `datastore` | string | Datastore for the VM disks. |
| `image_datastore` | string | Datastore for downloaded cloud images and LXC templates. Must allow `import` content. |
| `network.ip` | IPv4 | Static VM address. |
| `network.cidr` | integer | Subnet prefix, for example `24`. |
| `network.gateway` | IPv4 | Default gateway; also used as the first DNS resolver. |
| `deploy.path` | path | Directory on the VM where the Compose stack is copied. |
| `storage.virtiofs_shares` | boolean | Mount `/tank/immich` and `/tank/filebrowser` from directories on the Proxmox ZFS pool over virtiofs. Set to `true` in `config/infra.yaml`; leave `false` only to keep them on the VM disk. |

The Cloud Storage VM's CPU, memory, disk size, and network bridge are Terraform
variables, not `infra.yaml` keys. Their defaults are in
[`terraform/variables.tf`](../../terraform/variables.tf):

| Variable | Default | Purpose |
| --- | --- | --- |
| `vm_name` | `cloud-storage` | VM name. |
| `vm_cpu_cores` | `4` | CPU cores. |
| `vm_memory_mb` | `8192` | Memory in MiB. |
| `vm_disk_gb` | `64` | Disk size in GiB. |
| `vm_network_bridge` | `vmbr0` | Proxmox bridge for every VM and the LXC. |
| `proxmox_tls_insecure` | `true` | Skip TLS verification for the Proxmox API. |

Change a default in `terraform/variables.tf`, or override it for a single plan
with `-var`. The other hosts keep their sizes in `infra.yaml`.

### `playground`

A scratch Debian VM cloned from a template that already exists on Proxmox.

| Key | Type | Purpose |
| --- | --- | --- |
| `id` | integer | Proxmox VM ID. |
| `name` | string | VM name. |
| `template_vm_id` | integer | VMID of an existing Debian cloud template. Default `9000`. |
| `ip` | IPv4 | Static address. |
| `cpu_cores` | integer | CPU cores. |
| `memory_mb` | integer | Memory in MiB. |
| `disk_gb` | integer | Disk size in GiB. |

It reuses `cloud_storage.datastore`, `cloud_storage.network.cidr`,
`cloud_storage.network.gateway`, and `vm_network_bridge`. No shared storage is
mounted.

### `monitoring`

An unprivileged Debian LXC running Grafana, Prometheus, and Uptime Kuma.

| Key | Type | Purpose |
| --- | --- | --- |
| `id` | integer | Container ID. |
| `name` | string | Hostname and container name. |
| `datastore` | string | Datastore for the container disk. |
| `ip` | IPv4 | Static address. |
| `cpu_cores` | integer | CPU cores. |
| `memory_mb` | integer | Memory in MiB. |
| `disk_gb` | integer | Disk size in GiB. |
| `deploy.path` | path | Directory where the Compose stack is copied. |

It reuses the Cloud Storage VM's network, gateway, CIDR, bridge, and
`image_datastore`.

### `dns`

An Alpine VM running AdGuard Home and Traefik.

| Key | Type | Purpose |
| --- | --- | --- |
| `id` | integer | Proxmox VM ID. |
| `name` | string | VM name. |
| `datastore` | string | Datastore for the VM disk. |
| `bootstrap_user` | string | Image's default user with passwordless `doas`. Used to create and rotate the deployment account; Ansible locks it and removes its keys after each bootstrap. |
| `ip` | IPv4 | Static address; also the address local clients use as DNS and the Traefik ingress address. |
| `cpu_cores` | integer | CPU cores. |
| `memory_mb` | integer | Memory in MiB. |
| `disk_gb` | integer | Disk size in GiB. |
| `deploy.path` | path | Directory where the Compose stack is copied. |
| `data_path` | path | AdGuard configuration and data, outside the deploy path so a stack copy cannot delete it. |
| `domain` | string | Local split-horizon domain, for example `home.example.com`. |
| `acme_email` | email | Let's Encrypt account email for Traefik. |

The DNS VM reuses `cloud_storage.network.cidr`, `cloud_storage.network.gateway`,
`cloud_storage.datastore`, and `vm_network_bridge`.

## `config/secrets.enc.yaml`

Every credential is stored in this SOPS file, encrypted with the age recipient
in [`.sops.yaml`](../../.sops.yaml). The only GitHub secret is `SOPS_AGE_KEY`, the
private key that decrypts the file.

| Value | Used for |
| --- | --- |
| `proxmox_api_token_id`, `proxmox_api_token_secret` | Proxmox API token used by Terraform. |
| `proxmox_deploy_ssh_key`, `proxmox_deploy_ssh_public_key` | Deployment key for the Proxmox host. |
| `proxmox_host_key_fingerprint` | Pinned SHA256 fingerprint of the Proxmox SSH host key. |
| `cloud_storage_deploy_ssh_key`, `cloud_storage_deploy_ssh_public_key` | Deployment key injected into the Alpine VMs and used by Ansible. |
| `vm_root_password_hash` | Root console password hash for every VM and LXC. |
| `tailscale_oauth_client_id`, `tailscale_oauth_secret` | OAuth client used by CI runners. |
| `terraform_s3_access_key_id`, `terraform_s3_secret_access_key` | Cloudflare R2 credentials for the Terraform state backend. |
| `cf_dns_api_token` | Cloudflare DNS-01 token for Traefik. |
| `adguard_admin_password` | AdGuard Home admin password; Ansible renders a bcrypt hash. |

Edit a secret:

```bash
sops config/secrets.enc.yaml
git add config/secrets.enc.yaml
git commit -m "chore: rotate deployment secret"
```

SOPS decrypts to your editor and re-encrypts on save. Do not decrypt the file
into the working tree, and never commit `report-proxmox-state.conf`.

### GitHub secrets and variables

| Name | Kind | Purpose |
| --- | --- | --- |
| `SOPS_AGE_KEY` | secret | Age private key that decrypts `config/secrets.enc.yaml`. |

No other repository secret is required. The values that used to live in GitHub
variables now come from `config/infra.yaml`, and the rest are decrypted from the
SOPS file by the `load-secrets` action.

### `report-proxmox-state.conf`

This local, gitignored file is only used by `./prepare-proxmox.sh` and
`scripts/report-proxmox-state.sh` to build the encrypted secrets file.

| Value | Purpose |
| --- | --- |
| `TS_OAUTH_CLIENT_ID`, `TS_OAUTH_SECRET` | Tailscale OAuth client. |
| `GITHUB_PROXMOX_DEPLOY_KEY_PATH` | Path to the host deployment private key, or `generate`. |
| `GITHUB_CLOUD_STORAGE_DEPLOY_KEY_PATH` | Path to the VM deployment private key, or `generate`. |
| `TF_STATE_S3_KEY_ID`, `TF_STATE_S3_KEY_SECRET` | R2 access key pair. |
| `CF_DNS_API_TOKEN` | Cloudflare DNS-01 token. |
| `ADGUARD_ADMIN_PASSWORD` | AdGuard admin password. |
| `VM_ROOT_PASSWORD` | Optional; VM root console password. Prompted when unset. |

Start from [`report-proxmox-state.conf.example`](../../report-proxmox-state.conf.example).

## Where to change what

| Change | File |
| --- | --- |
| VM or LXC address, ID, size, datastore | `config/infra.yaml` |
| Cloud Storage VM CPU, memory, disk, bridge | `terraform/variables.tf` |
| Cloud image URL, checksum, template VMID | `terraform/templates/<name>.yaml` |
| Selected cloud image | `config/infra.yaml` → `cloud_storage.template` |
| Proxmox node, host, ZFS pool | `config/infra.yaml` |
| Administrator keys | `config/ssh/admin/*.pub` |
| Any credential | `config/secrets.enc.yaml` via `sops` |
| Terraform state bucket or endpoint | `terraform/backend.hcl` |
| Compose services, ports, volumes | `docker/<stack>/compose.yml` |
| Traefik routers and backends | `docker/dns/traefik/dynamic.yml` |
| AdGuard rewrites and filters | `ansible/templates/AdGuardHome.yaml.j2` |
| Ansible packages or provisioning steps | `ansible/<host>.yml` |
| Deployment order or change detection | `.github/workflows/deploy.yml` |

## Related

- [Getting started](getting-started.md) for the first run.
- [Add a VM or LXC](add-host.md) when adding a new block to `infra.yaml`.
- [Add a VM image](add-image.md) for template profiles.
- [Operations](operations.md) for secrets rotation and state.
