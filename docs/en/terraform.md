# Terraform

Terraform owns the Proxmox layer: it downloads cloud images, creates the managed
template, clones the VMs, and creates the monitoring LXC. It reads the committed
infrastructure file directly, so the workflow does not parse YAML.

## Files

| File | Contents |
| --- | --- |
| `terraform/main.tf` | Provider, SOPS data source, locals, and all resources. |
| `terraform/variables.tf` | Cloud Storage VM size, name, bridge, and TLS verification. |
| `terraform/outputs.tf` | Host names and addresses for the provisioned guests. |
| `terraform/backend.hcl` | Partial S3 backend configuration for Cloudflare R2. |
| `terraform/templates/*.yaml` | Cloud-image profiles. |
| `terraform/.terraform.lock.hcl` | Provider lock file. |

Providers:

- [`bpg/proxmox`](https://registry.terraform.io/providers/bpg/proxmox/latest)
  `0.84.0` for Proxmox resources.
- [`carlpett/sops`](https://registry.terraform.io/providers/carlpett/sops/latest)
  `1.3.0` to decrypt `config/secrets.enc.yaml`.

Terraform `>= 1.6.0` is required; CI pins `1.13.3`.

## Configuration flow

```mermaid
flowchart LR
    Infra["config/infra.yaml"] -->|yamldecode| Locals
    Secrets["config/secrets.enc.yaml"] -->|sops_file| Locals
    Profile["terraform/templates/*.yaml"] -->|yamldecode| Locals
    Locals --> Resources
    Env["PROXMOX_VE_API_TOKEN<br/>AWS_ACCESS_KEY_ID / SECRET"] --> Provider
```

`local.cfg` is the decoded `config/infra.yaml`. `local.secrets` is the decrypted
SOPS data source. `local.template` is the profile selected by
`cloud_storage.template`.

The Proxmox API token is not read from the SOPS data source because provider
configuration cannot reference a data source. It comes from
`PROXMOX_VE_API_TOKEN`, exported by the `load-secrets` action. The format is
`<token-id>=<token-secret>`.

## Resources

| Resource | Purpose |
| --- | --- |
| `proxmox_virtual_environment_download_file.cloud_template_image` | Downloads and verifies the selected cloud image on the Proxmox node. |
| `proxmox_virtual_environment_vm.template` | Creates the reusable managed template from the image. |
| `proxmox_virtual_environment_hardware_mapping_dir.virtiofs` | Creates the `immich` and `filebrowser` directory mappings on the Proxmox node when `cloud_storage.storage.virtiofs_shares` is `true`. |
| `terraform_data.cloud_storage_rebootstrap` | Forces one replacement of the Cloud Storage VM so cloud-init runs again. |
| `proxmox_virtual_environment_vm.cloud_storage` | Clones the managed template and attaches the virtiofs shares for Immich/FileBrowser storage. |
| `proxmox_virtual_environment_vm.playground` | Clones an existing Debian template by `playground.template_vm_id`. |
| `proxmox_virtual_environment_vm.dns` | Clones the managed Alpine template for AdGuard and Traefik. |
| `proxmox_virtual_environment_download_file.lxc_template` | Downloads the Debian 12 LXC template. |
| `proxmox_virtual_environment_container.monitoring` | Creates the unprivileged monitoring LXC. |

### Managed template

`proxmox_virtual_environment_download_file` uses `content_type = "import"` and
stores the image in `cloud_storage.image_datastore`. The template VM imports it
as a `raw` disk, which LVM-thin storage requires, and is created with
`template = true` and `started = false`.

The image URL, file name, checksum, checksum algorithm, template name, and
template VMID come only from the profile file. Nothing in the workflow
duplicates them.

### Cloud Storage VM

The VM clones the managed template with `full = true`, gets the static address
from `cloud_storage.network`, and sets DNS to the gateway plus `1.1.1.1`.
Cloud-init creates `cloud_storage.bootstrap_user` with the VM deployment public
key and a password derived from the deployment private key. That password exists
so cloud-init-created accounts are not locked by a PAM-backed sshd; Ansible
disables password authentication once it takes over.

`terraform_data.cloud_storage_rebootstrap` is a one-time replacement trigger.
Changing its `input` value recreates the Cloud Storage VM. Remove or change it
only when you intend a rebuild.

When `cloud_storage.storage.virtiofs_shares` is `true`, Terraform creates the
`immich` and `filebrowser` directory mappings on the Proxmox node and adds both
as `virtiofs` devices on the VM. `./prepare-proxmox.sh` creates the `/tank`
directories and grants the API user `Mapping` privileges; Terraform does not
create them.

### Playground VM

The playground VM does not use the managed template. It clones the VMID in
`playground.template_vm_id`, which must already exist on the Proxmox node. It
reuses the Cloud Storage datastore, subnet, gateway, and bridge, and has no
shared storage.

### DNS VM

The DNS VM clones the managed Alpine template. It uses public resolvers
(`1.1.1.1`, `9.9.9.9`) for itself so a broken AdGuard configuration cannot take
the VM's DNS down.

### Monitoring LXC

The LXC is unprivileged and has `features { nesting = true }`, which Docker
needs inside an unprivileged container. `keyctl` and `fuse` would help but
Proxmox restricts those feature flags to `root@pam`; Docker still runs with
`nesting` only. The container is started on boot, and its root account receives
the deployment key plus the administrator keys.

The Debian LXC template URL is currently hard-coded in `main.tf`. Change it
there if you need a different distribution or release; see
[Add a VM image](add-image.md#lxc-templates).

## Variables

| Variable | Default | Used by |
| --- | --- | --- |
| `proxmox_tls_insecure` | `true` | Provider; skips TLS verification for a self-signed Proxmox API certificate. |
| `vm_name` | `cloud-storage` | Cloud Storage VM name. |
| `vm_cpu_cores` | `4` | Cloud Storage VM CPU. |
| `vm_memory_mb` | `8192` | Cloud Storage VM memory. |
| `vm_disk_gb` | `64` | Cloud Storage VM disk. |
| `vm_network_bridge` | `vmbr0` | Bridge for every VM and the LXC. |

Other hosts keep their sizes in `config/infra.yaml`.

## Cloud-image profiles

A profile is a small YAML file:

```yaml
name: "alpine-324-cloud-template"
vm_id: 9001
image_url: "https://dl-cdn.alpinelinux.org/alpine/v3.24/releases/cloud/alpine-3.24.4-x86_64-cloudinit-r0.qcow2"
image_file_name: "alpine-324.qcow2"
image_checksum: "<raw hex checksum>"
image_checksum_algorithm: "sha512"
```

| Key | Meaning |
| --- | --- |
| `name` | Proxmox template name. |
| `vm_id` | VMID for the managed template. Must not collide with a VM. |
| `image_url` | Direct download URL. |
| `image_file_name` | File name stored on the Proxmox datastore. |
| `image_checksum` | Expected checksum value. |
| `image_checksum_algorithm` | Algorithm accepted by the provider, such as `sha512` or `sha256`. |

The profile used by the Cloud Storage VM and DNS VM is selected with
`cloud_storage.template` in `config/infra.yaml`. The value is the file name
without `.yaml`.

Terraform downloads and verifies the image on the Proxmox node, then creates the
template. The image is not stored in Git. See
[Add a VM image](add-image.md) for the full procedure.

## State

State is stored in a Cloudflare R2 bucket through the S3 backend. The bucket,
key, endpoint, and S3 compatibility flags are committed in
`terraform/backend.hcl`; only the access key pair is secret.

```bash
export AWS_ACCESS_KEY_ID=...
export AWS_SECRET_ACCESS_KEY=...
export PROXMOX_VE_API_TOKEN=...
export SOPS_AGE_KEY_FILE=~/.config/sops/age/keys.txt

terraform -chdir=terraform init -backend-config=backend.hcl
terraform -chdir=terraform state list
```

The SOPS provider marks values sensitive in CLI output, but decrypted values are
still stored in state. The bucket therefore contains the credentials from
`config/secrets.enc.yaml`; restrict access to the deployment identity and
administrators. Never mirror state into this public repository.

The CD workflow encrypts the plan before uploading it and applies exactly that
plan. See [CI/CD](ci-cd.md#2-terraform-plan) and
[Operations](operations.md#terraform-state).

## Local commands

```bash
# Formatting and validation (no backend, no credentials)
terraform -chdir=terraform fmt -check -recursive
terraform -chdir=terraform init -backend=false
terraform -chdir=terraform validate

# Plan and apply with the real backend
terraform -chdir=terraform init -backend-config=backend.hcl
terraform -chdir=terraform plan -out=tfplan
terraform -chdir=terraform apply tfplan
```

`terraform plan` needs the SOPS age key and the Proxmox API token. Local applies
bypass the encrypted-plan flow used by CD; prefer the workflow for changes that
matter.

## Outputs

`terraform/outputs.tf` exposes the name and address of each guest:
`cloud_storage_host_ip`, `cloud_storage_host_name`, `monitoring_host_ip`,
`monitoring_host_name`, `playground_host_ip`, `playground_host_name`,
`dns_host_ip`, and `dns_host_name`.

## Related

- [Add a VM or LXC](add-host.md) to add a resource.
- [Add a VM image](add-image.md) to add or switch a profile.
- [Ansible](ansible.md) for the configuration layer.
- [Operations](operations.md) for state and recovery.
