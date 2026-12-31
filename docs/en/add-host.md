# Add a VM or LXC

This guide adds a new host end to end: configuration, JSON Schema, Terraform,
Ansible, Docker, and the CD workflow. It uses a fictional Alpine VM named
`media` at `10.10.10.41` and notes the differences for a Debian LXC.

Before you start, choose the host ID (must not collide with an existing VM or
LXC), an unused static address on the `cloud_storage` subnet, and a base image:

- **Managed Alpine VM:** clone `proxmox_virtual_environment_vm.template` (the
  same template as `cloud-storage` and `dns`).
- **Existing template:** clone by VMID, like `playground`.
- **New cloud image:** create a profile first with [Add a VM image](add-image.md).
- **LXC:** use the Debian LXC template already downloaded by Terraform.

## Files to touch

| File | Change |
| --- | --- |
| `config/infra.yaml` | Add the host block. |
| `config/infra.schema.json` | Add the block to `required` and define its properties. |
| `terraform/main.tf` | Add locals and a resource. |
| `terraform/outputs.tf` | Optionally expose name and address. |
| `ansible/inventory/proxmox.yml` | Add a host group. |
| `ansible/<host>.yml` | Add a playbook. |
| `docker/<stack>/compose.yml` | Add the Compose stack (if the host runs services). |
| `.github/workflows/deploy.yml` | Add address outputs, environment variables, bootstrap, and playbook run. |
| `docs/en/*` | Document the host and link it from the index. |

## 1. Add the host to `config/infra.yaml`

Add a top-level block:

```yaml
# Media VM. Cloned from the managed Alpine template.
media:
  id: 124
  name: "media"
  datastore: "local-lvm"
  bootstrap_user: "alpine"
  # Reuse cloud_storage networking: same subnet, gateway, and CIDR.
  ip: "10.10.10.41"
  cpu_cores: 2
  memory_mb: 2048
  disk_gb: 16
  deploy:
    path: "/opt/media"
```

The block name (`media`) becomes the key in Terraform (`local.cfg.media`) and in
Ansible (`media.*` in the playbook).

For a Debian LXC omit `bootstrap_user` (Terraform installs the root key
directly):

```yaml
notes:
  id: 125
  name: "notes"
  datastore: "local-lvm"
  ip: "10.10.10.42"
  cpu_cores: 1
  memory_mb: 1024
  disk_gb: 8
  deploy:
    path: "/opt/notes"
```

## 2. Extend `config/infra.schema.json`

`additionalProperties` is `false` for the root object and every block, so CI
rejects the new key until the schema is updated.

Add the block name to the root `required` list:

```json
"required": ["access", "proxmox", "cloud_storage", "playground", "monitoring", "dns", "media"]
```

Then add `media` under `properties`:

```json
"media": {
  "type": "object",
  "additionalProperties": false,
  "required": ["id", "name", "datastore", "bootstrap_user", "ip", "cpu_cores", "memory_mb", "disk_gb", "deploy"],
  "properties": {
    "id": { "$ref": "#/$defs/vmId" },
    "name": { "type": "string", "minLength": 1 },
    "datastore": { "type": "string", "minLength": 1 },
    "bootstrap_user": { "type": "string", "minLength": 1 },
    "ip": { "type": "string", "format": "ipv4" },
    "cpu_cores": { "type": "integer", "minimum": 1 },
    "memory_mb": { "type": "integer", "minimum": 512 },
    "disk_gb": { "type": "integer", "minimum": 1 },
    "deploy": { "$ref": "#/$defs/deployPath" }
  }
}
```

If you use `cpu_cores`, `memory_mb`, and `disk_gb` as in the snippet, include
their property definitions above. Validate:

```bash
check-jsonschema --schemafile config/infra.schema.json config/infra.yaml
```

## 3. Add the Terraform resource

Add locals in `terraform/main.tf`:

```hcl
media_id             = local.cfg.media.id
media_name           = local.cfg.media.name
media_datastore      = local.cfg.media.datastore
media_ipv4           = local.cfg.media.ip
media_cpu            = local.cfg.media.cpu_cores
media_memory         = local.cfg.media.memory_mb
media_disk_gb        = local.cfg.media.disk_gb
media_bootstrap_user = local.cfg.media.bootstrap_user
```

### VM cloned from the managed Alpine template

```hcl
resource "proxmox_virtual_environment_vm" "media" {
  name      = local.media_name
  node_name = local.proxmox_node
  vm_id     = local.media_id
  started   = true

  clone {
    datastore_id = local.media_datastore
    vm_id        = proxmox_virtual_environment_vm.template.vm_id
    full         = true
  }

  cpu {
    cores = local.media_cpu
  }

  memory {
    dedicated = local.media_memory
  }

  disk {
    datastore_id = local.media_datastore
    interface    = "scsi0"
    size         = local.media_disk_gb
  }

  network_device {
    bridge = var.vm_network_bridge
  }

  initialization {
    datastore_id = local.media_datastore

    dns {
      servers = [local.vm_ipv4_gateway, "1.1.1.1"]
    }

    ip_config {
      ipv4 {
        address = "${local.media_ipv4}/${local.vm_ipv4_cidr}"
        gateway = local.vm_ipv4_gateway
      }
    }

    # The image user has passwordless doas; bootstrap uses it once.
    user_account {
      username = local.media_bootstrap_user
      keys     = [local.vm_deploy_ssh_public_key]
      password = local.vm_deploy_password
    }
  }
}
```

`local.vm_ipv4_gateway` and `local.vm_ipv4_cidr` come from the
`cloud_storage.network` block, matching the existing VMs. Use
`local.dns_ipv4`/`local.dns_datastore` instead if the host should not share the
Cloud Storage datastore.

### LXC using the Debian template

```hcl
resource "proxmox_virtual_environment_container" "notes" {
  node_name     = local.proxmox_node
  vm_id         = local.notes_id
  unprivileged  = true
  started       = true
  start_on_boot = true

  features {
    nesting = true
  }

  operating_system {
    template_file_id = proxmox_virtual_environment_download_file.lxc_template.id
    type             = "debian"
  }

  cpu {
    cores = local.notes_cpu
  }

  memory {
    dedicated = local.notes_memory
    swap      = 0
  }

  disk {
    datastore_id = local.notes_datastore
    size         = local.notes_disk_gb
  }

  network_interface {
    name   = "eth0"
    bridge = var.vm_network_bridge
  }

  initialization {
    hostname = local.notes_name

    dns {
      servers = [local.vm_ipv4_gateway, "1.1.1.1"]
    }

    ip_config {
      ipv4 {
        address = "${local.notes_ipv4}/${local.vm_ipv4_cidr}"
        gateway = local.vm_ipv4_gateway
      }
    }

    user_account {
      keys = concat([local.vm_deploy_ssh_public_key], local.admin_authorized_keys)
    }
  }
}
```

The existing `lxc_template` is the Debian 12 standard tarball. If you need a
different distribution, change its URL in `terraform/main.tf` as described in
[Add a VM image](add-image.md#lxc-templates). Add the matching locals for
`notes_*` in the same `locals` block.

### Output and validation

Add an output to `terraform/outputs.tf`:

```hcl
output "media_host_ip" {
  value = local.media_ipv4
}

output "media_host_name" {
  value = local.media_name
}
```

Validate:

```bash
terraform -chdir=terraform fmt -recursive
terraform -chdir=terraform init -backend=false
terraform -chdir=terraform validate
```

## 4. Add an Ansible inventory group and playbook

Add the group to [`ansible/inventory/proxmox.yml`](../../ansible/inventory/proxmox.yml):

```yaml
    media_hosts:
      hosts:
        media_vm:
          ansible_host: "{{ infra.media.ip }}"
          ansible_user: "{{ infra.access.deploy_user }}"
```

For a Debian LXC use `ansible_user: root`, like `monitoring_hosts`.

Create `ansible/media.yml`. For an Alpine VM, copy the access, DNS, package,
Docker, and SSH hardening tasks from
[`ansible/cloud-storage.yml`](../../ansible/cloud-storage.yml). Those tasks set the
root console password, create `admin` with the committed keys, lock `alpine`,
grant `deployer` sudo and Docker access, and harden `sshd`. A minimal playbook
that only installs Docker would leave those tasks undone.

A starting point with the Docker and deployment tasks:

```yaml
---
- name: Configure the Media VM
  hosts: media_hosts
  become: true
  gather_facts: true

  vars_files:
    - ../config/infra.yaml

  vars:
    secrets: "{{ lookup('community.sops.sops', playbook_dir ~ '/../config/secrets.enc.yaml') | from_yaml }}"

  pre_tasks:
    - name: Wait up to five minutes for cloud-init
      ansible.builtin.command:
        cmd: timeout 300 cloud-init status --wait
      changed_when: false
      failed_when: false

    - name: Verify the deployment settings are configured
      ansible.builtin.assert:
        that:
          - media.deploy.path | length > 0
          - cloud_storage.network.gateway | length > 0

  tasks:
    - name: Configure DNS resolvers
      ansible.builtin.copy:
        dest: /etc/resolv.conf
        mode: "0644"
        content: |
          nameserver {{ cloud_storage.network.gateway }}
          nameserver 1.1.1.1

    - name: Install base packages
      ansible.builtin.package:
        name:
          - ca-certificates
          - curl
          - python3
          - rsync
          - sudo
        state: present

    - name: Install Docker Engine and Compose
      ansible.builtin.package:
        name:
          - docker
          - docker-cli-compose
        state: present
        update_cache: true

    - name: Enable the Docker service
      ansible.builtin.service:
        name: docker
        state: started
        enabled: true

    - name: Create the deployment directory
      ansible.builtin.file:
        path: "{{ media.deploy.path }}"
        state: directory
        owner: "{{ access.deploy_user }}"
        group: "{{ access.deploy_user }}"
        mode: "0755"

    - name: Copy the Compose stack
      ansible.builtin.copy:
        src: ../docker/media/
        dest: "{{ media.deploy.path }}/"
        owner: "{{ access.deploy_user }}"
        group: "{{ access.deploy_user }}"
        mode: preserve

    - name: Deploy the Media stack
      community.docker.docker_compose_v2:
        project_src: "{{ media.deploy.path }}"
        state: present
        pull: always
        remove_orphans: true
        wait: true
        wait_timeout: 300
```

For a Debian host, replace the Alpine package tasks with the Debian pattern from
[`ansible/monitoring.yml`](../../ansible/monitoring.yml): `ansible.builtin.apt` for
`docker.io`, the `get_url` Compose plugin task, and `ansible_user` assumptions.
Do not copy Alpine `apk` package names to Debian.

If the stack needs a `.env`, add an `ansible.builtin.copy` task with mode `0600`
and values from `secrets`, as `ansible/dns.yml` does. Never write secrets into
the repository.

Add a handler to reload `sshd` if your copied access tasks notify one.

## 5. Add the Docker stack

Create `docker/media/compose.yml`:

```yaml
services:
  app:
    image: example/app:stable
    container_name: media-app
    restart: unless-stopped
    ports:
      - "8096:8096"
    volumes:
      - media-data:/data

volumes:
  media-data:
```

The playbook copies the whole `docker/media/` directory to
`media.deploy.path`, so keep the Compose file and any service configuration
there. Define additional bind mounts as directories that the playbook creates
first. See [Docker](docker.md) for stack details and validation.

## 6. Wire the host into the CD workflow

Edit [`.github/workflows/deploy.yml`](../../.github/workflows/deploy.yml) and
[`scripts/deploy-workloads.sh`](../../scripts/deploy-workloads.sh):

1. **Resolve the address** in the `Resolve guest settings` step. Add the new
   keys to the `values` dictionary:

   ```python
   "media_host_ip": config["media"]["ip"],
   "media_bootstrap_user": config["media"]["bootstrap_user"],
   ```

   The workflow fails if any value in this dictionary is empty.

2. **Export the variables** in the `Run Ansible and Compose deployments` step's
   `env` block:

   ```yaml
   MEDIA_HOST_IP: ${{ steps.infra.outputs.media_host_ip }}
   MEDIA_BOOTSTRAP_USER: ${{ steps.infra.outputs.media_bootstrap_user }}
   ```

3. **Add a deploy function** in `scripts/deploy-workloads.sh`. Extend the usage
   message and `run_workload` case with `media`, then add a function next to the
   existing hosts. For an Alpine VM:

   ```bash
   deploy_media() {
   	require_env MEDIA_HOST_IP MEDIA_BOOTSTRAP_USER \
   		CLOUD_STORAGE_GATEWAY CLOUD_STORAGE_DEPLOY_SSH_KEY_FILE
   	test -f ansible/media.yml
   	bash scripts/bootstrap-alpine-deploy.sh \
   		"${MEDIA_HOST_IP}" "${CLOUD_STORAGE_GATEWAY}" \
   		"Media VM" "${PROXMOX_DEPLOY_USER}" "${MEDIA_BOOTSTRAP_USER}"
   	ansible media_hosts -i ansible/inventory/proxmox.yml \
   		-m wait_for_connection -a 'timeout=300' "${ansible_common_args[@]}"
   	ansible-playbook -i ansible/inventory/proxmox.yml --limit media_hosts \
   		"${ansible_common_args[@]}" ansible/media.yml
   }
   ```

   For a Debian LXC or existing template, skip the Alpine bootstrap and use the
   guest-key wait as `deploy_monitoring` does:

   ```bash
   deploy_media() {
   	require_env MEDIA_HOST_IP
   	test -f ansible/media.yml
   	bash scripts/wait-for-proxmox-guest-key.sh \
   		"${MEDIA_HOST_IP}" "Media LXC" 300
   	ansible media_hosts -i ansible/inventory/proxmox.yml \
   		-m wait_for_connection -a 'timeout=300' "${ansible_common_args[@]}"
   	ansible-playbook -i ansible/inventory/proxmox.yml --limit media_hosts \
   		"${ansible_common_args[@]}" ansible/media.yml
   }
   ```

   All selected workloads run in parallel, so the new playbook must not depend on
   another workload being configured during the same run.

4. **Check change detection.** Add a `media` filter to `detect-changes` with the
   host-specific paths and the shared deploy inputs, for example:

   ```yaml
   media:
       - 'ansible/media.yml'
       - 'ansible/inventory/**'
       - 'config/**'
       - '.github/actions/**'
       - 'scripts/wait-for-proxmox-guest-key.sh'
       - 'scripts/proxmox-known-hosts.sh'
       - 'scripts/deploy-workloads.sh'
       - 'docker/media/**'
   ```

   Add the Alpine bootstrap script too if the host uses it. Then add
   `MEDIA: ${{ steps.filter.outputs.media }}` to the `Resolve deploy workloads`
   step's env block and include `media` in the `hosts` array in both branches of
   that step. Existing shared filters (`config/**`, `ansible/inventory/**`, and
   `.github/actions/**`) already trigger all hosts; `terraform` and
   `force_deploy` select all four existing hosts, so add `media` there as well.

5. **File checks.** The deploy function checks that `ansible/media.yml` exists
   with `test -f` before running, and `require_env` validates the variables it
   uses.

## 7. Document and validate

Add a component page under `docs/en/` if the host runs user-facing services, and
link it from [`docs/en/README.md`](README.md) and the root [`README.md`](../../README.md)
services table. Update [Configuration](configuration.md) with the new
`config/infra.yaml` fields.

Run the local validation suite:

```bash
terraform -chdir=terraform fmt -check -recursive
terraform -chdir=terraform init -backend=false && terraform -chdir=terraform validate
check-jsonschema --schemafile config/infra.schema.json config/infra.yaml
ansible-lint ansible/
docker compose -f docker/media/compose.yml config --quiet
bash scripts/validate-layout.sh
shellcheck scripts/*.sh prepare-proxmox.sh prepare-proxmox-remote.sh
```

Commit on a `feat/<name>` branch, open a pull request, and after merge push to
`main` or run **CD - Deploy to Proxmox** manually with `force_deploy`.

## 8. Verify

1. Check the **1. Terraform Plan** job: the new VM or LXC should be created
   before apply.
2. Check the deploy job logs for the bootstrap, `wait_for_connection`, and the
   `ansible-playbook` run; each selected host prints its own log section.
3. Verify SSH:

   ```bash
   ssh -J deployer@<proxmox-host> deployer@10.10.10.41
   ```

   For the LXC, use `root@10.10.10.42`; for the playground, `debian@...`.

4. On the guest:

   ```bash
   docker version
   docker compose version
   cd /opt/media
   docker compose ps
   ```

5. For services with a UI, open the port or route it through Traefik and DNS.
   Add a router in `docker/dns/traefik/dynamic.yml` and a rewrite in
   `ansible/templates/AdGuardHome.yaml.j2`; see [DNS](dns.md).

## Common pitfalls

| Symptom | Cause |
| --- | --- |
| CI fails on schema | The new block is missing from `config/infra.schema.json` or a property type does not match. |
| Terraform fails on address | The address is outside the `cloud_storage.network` CIDR or the VMID is already used. |
| Bootstrap times out | `bootstrap_user` does not match the image's default user, or the VM has no route/DNS to the package mirror. |
| Ansible cannot connect | Guest host key was not scanned through the jump host, or the deployment key is not in `ssh-agent` for a local run. |
| SSH works but sudo fails | The bootstrap did not run on an Alpine VM; rerun `scripts/bootstrap-alpine-deploy.sh`. |
| Stack not deployed after push | Change detection did not match the modified paths, or the workflow was not run with `force_deploy`. |

## Related

- [Add a VM image](add-image.md)
- [Configuration](configuration.md)
- [Terraform](terraform.md)
- [Ansible](ansible.md)
- [Docker](docker.md)
- [CI/CD](ci-cd.md)
