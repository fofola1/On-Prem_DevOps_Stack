# Add a VM image

Cloud images are not stored in Git. Terraform downloads them on the Proxmox
node from a profile that records the URL, file name, checksum, and template
VMID. This page explains how to add a profile, switch the selected image, and
use an existing template.

## Managed cloud-image profiles

Profiles live in `terraform/templates/<name>.yaml`. The active profile for the
Cloud Storage and DNS VMs is selected by `cloud_storage.template` in
`config/infra.yaml`.

### 1. Create a profile

Copy an existing file and update every value:

```bash
cp terraform/templates/alpine-324.yaml terraform/templates/ubuntu-2404.yaml
```

```yaml
# Cloud image profile used by the managed Cloud Storage template.
# Selected with cloud_storage.template in config/infra.yaml (file name without
# the .yaml suffix); read by Terraform with yamldecode().
name: "ubuntu-2404-cloud-template"
vm_id: 9002
image_url: "https://cloud-images.ubuntu.com/noble/current/noble-server-cloudimg-amd64.img"
image_file_name: "ubuntu-2404.qcow2"
image_checksum: "<sha256 hex digest>"
image_checksum_algorithm: "sha256"
```

| Field | Required | Notes |
| --- | --- | --- |
| `name` | yes | Proxmox template name. |
| `vm_id` | yes | Template VMID; must not collide with an existing VM or LXC. |
| `image_url` | yes | Direct download URL to the cloud image. |
| `image_file_name` | yes | File name stored on the Proxmox datastore. Keep a disk-image extension appropriate to the format, such as `.qcow2`. |
| `image_checksum` | yes | Raw checksum hex digest, without an algorithm prefix. |
| `image_checksum_algorithm` | yes | Algorithm accepted by the provider, for example `sha256` or `sha512`. |

Get the checksum from the image provider, or compute it:

```bash
curl --fail --location --output /tmp/image.qcow2 "<image_url>"
sha256sum /tmp/image.qcow2
```

Use a checksum from the upstream provider when one is published; do not commit
the downloaded image.

The profile selects the image URL and checksum. The template's CPU (2 cores)
and memory (2048 MiB) are fixed in
[`terraform/main.tf`](../../terraform/main.tf); edit the template resource if you
need different template defaults.

### 2. Select the profile

```yaml
# config/infra.yaml
cloud_storage:
  template: "ubuntu-2404"
```

The value is the profile file name without `.yaml`. Validate the config against
the schema:

```bash
check-jsonschema --schemafile config/infra.schema.json config/infra.yaml
```

### 3. Plan and deploy

```bash
terraform -chdir=terraform fmt -check -recursive
terraform -chdir=terraform init -backend=false
terraform -chdir=terraform validate
```

Commit the profile and config. Push to `main` or run **CD - Deploy to Proxmox**
manually with `force_deploy` enabled. Terraform downloads and verifies the image,
creates the template VM, and plans the VM changes.

> **Review the plan before applying.** Changing `cloud_storage.template` can
> replace the managed template and, depending on the clone inputs, the Cloud
> Storage VM. Back up `/tank` data and the Compose volumes first, then check the
> plan in the **1. Terraform Plan** job. Do not treat a template switch as an
> in-place image upgrade.

### Image requirements

- The image must be cloud-init enabled and importable as a disk (qcow2 or raw).
- LVM-thin datastores require a raw imported disk; Terraform sets the template
  disk `file_format = "raw"`.
- The image's default user must be able to create the deployment account. For
  Alpine profiles this is `alpine` with passwordless `doas`; set
  `cloud_storage.bootstrap_user` to the matching user for another image.
- `cloud_storage.image_datastore` must be a storage that allows `import`
  content. The setup script enables `import` on the configured image datastore
  when needed.

## Existing templates (no download)

The `playground` VM clones an existing Proxmox template by VMID and never uses
the managed profile. Use this when you already have a template on the node or
want to build it manually.

1. Download and import the image on the Proxmox host:

   ```bash
   wget -O /var/lib/vz/template/iso/debian-12.qcow2 \
     https://cloud.debian.org/images/cloud/bookworm/latest/debian-12-genericcloud-amd64.qcow2
   qm create 9000 --name debian-12-cloud-template --memory 2048 --cores 2 \
     --net0 virtio,bridge=vmbr0
   qm importdisk 9000 /var/lib/vz/template/iso/debian-12.qcow2 local-lvm
   qm set 9000 --scsihw virtio-scsi-pci --scsi0 local-lvm:vm-9000-disk-0
   qm set 9000 --ide2 local-lvm:cloudinit --boot c --bootdisk scsi0 \
     --serial0 socket --vga serial0
   qm template 9000
   ```

   Adjust the VMID, bridge, and storage names for your host. The template must
   include a cloud-init drive.

2. Set the VMID in `config/infra.yaml`:

   ```yaml
   playground:
     template_vm_id: 9000
   ```

3. Apply with Terraform. Terraform clones the template, sets the deployment
   key and a cloud-init account (`debian`), and configures the static address.

The playground playbook expects the Debian cloud-init user `debian` with
passwordless sudo. If you use another image, update the `ansible_user` in
`ansible/inventory/proxmox.yml` and the playbook assumptions.

## LXC templates

The monitoring container downloads a Debian 12 LXC template through
`proxmox_virtual_environment_download_file.lxc_template` in
[`terraform/main.tf`](../../terraform/main.tf). Its URL and file name are not in
`config/infra.yaml` yet. To use a different LXC image, update `url` and
`file_name` there, and keep `content_type = "vztmpl"` and
`datastore_id = local.cfg.cloud_storage.image_datastore`.

LXC templates are distribution tarballs, not cloud images. They do not use a
`terraform/templates/*.yaml` profile.

## Related

- [Terraform](terraform.md#cloud-image-profiles) for how profiles are loaded.
- [Configuration](configuration.md#cloud_storage) for the values that select
  and store images.
- [Add a VM or LXC](add-host.md) for new hosts.
- [Operations](operations.md#backups) before replacing a VM.
