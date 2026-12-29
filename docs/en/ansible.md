# Ansible

Ansible configures the guests after Terraform has created them. It creates
users, installs packages, hardens SSH, prepares storage, renders configuration,
copies Compose stacks, and reconciles them with Docker Compose v2.

## Inventory

[`ansible/inventory/proxmox.yml`](../../ansible/inventory/proxmox.yml) defines one
group per host role. Addresses and users are not duplicated in the inventory:
a group variable loads `config/infra.yaml` once and every host references it.

```yaml
all:
  vars:
    infra: "{{ lookup('file', inventory_dir + '/../../config/infra.yaml') | from_yaml }}"
  children:
    cloud_storage_hosts:
      hosts:
        cloud_storage_vm:
          ansible_host: "{{ infra.cloud_storage.network.ip }}"
          ansible_user: "{{ infra.access.deploy_user }}"
    monitoring_hosts:
      hosts:
        monitoring_vm:
          ansible_host: "{{ infra.monitoring.ip }}"
          ansible_user: root
    playground_hosts:
      hosts:
        playground_vm:
          ansible_host: "{{ infra.playground.ip }}"
          ansible_user: debian
    dns_hosts:
      hosts:
        dns_vm:
          ansible_host: "{{ infra.dns.ip }}"
          ansible_user: "{{ infra.access.deploy_user }}"
```

| Group | User | Notes |
| --- | --- | --- |
| `cloud_storage_hosts` | `access.deploy_user` | Alpine VM; deployment user is created by the bootstrap script. |
| `monitoring_hosts` | `root` | Unprivileged Debian LXC; Terraform installs the root key. |
| `playground_hosts` | `debian` | Debian cloud-init account with passwordless sudo. |
| `dns_hosts` | `access.deploy_user` | Alpine VM; same bootstrap flow as cloud storage. |
| `proxmox_hosts` | `access.deploy_user` | Proxmox host; used as the jump host, not configured by a playbook. |

Show the resolved inventory:

```bash
ansible-inventory -i ansible/inventory/proxmox.yml --graph
```

## Playbooks

| Playbook | Group | What it does |
| --- | --- | --- |
| [`cloud-storage.yml`](../../ansible/cloud-storage.yml) | `cloud_storage_hosts` | Waits for cloud-init, writes DNS, installs base packages and Docker, creates `admin` and `deployer`, locks the image user, mounts `/tank/immich` and `/tank/filebrowser` over virtiofs, prepares nested directories and FileBrowser config, hardens SSH, copies and starts the Cloud Storage stack. |
| [`dns.yml`](../../ansible/dns.yml) | `dns_hosts` | Same access and Docker setup, renders `AdGuardHome.yaml.j2` to `dns.data_path`, writes a mode-`0600` `.env`, copies and starts the DNS stack. |
| [`monitoring.yml`](../../ansible/monitoring.yml) | `monitoring_hosts` | Installs Debian packages, Docker, and the Compose v2 plugin, writes `.env`, copies and starts the monitoring stack. |
| [`playground.yml`](../../ansible/playground.yml) | `playground_hosts` | Installs base packages, Docker, and the Compose v2 plugin. Deploys no stack. |

## Shared pattern

Every playbook follows the same shape:

1. `hosts` selects an inventory group and `become: true` enables privilege
   escalation.
2. `vars_files` loads `config/infra.yaml` so the playbook sees the same values
   as Terraform.
3. A `secrets` variable decrypts `config/secrets.enc.yaml` with the
   [`community.sops.sops`](https://docs.ansible.com/ansible/latest/collections/community/sops/)
   lookup on the controller. Values are never written to the repository.
4. `pre_tasks` wait for cloud-init, print its status, and assert that required
   configuration values are present.
5. Access tasks run first, so a later failure cannot lock out the administrator.
6. Packages and Docker are installed with the distribution package manager.
7. The stack directory is copied with `ansible.builtin.copy` and started with
   [`community.docker.docker_compose_v2`](https://docs.ansible.com/ansible/latest/collections/community/docker/docker_compose_v2_module.html).
8. Handlers reload `sshd` or restart AdGuard when their configuration changes.

The Alpine playbooks install `docker` and `docker-cli-compose` with `apk`. The
Debian playbooks install `docker.io` with `apt` and download the Compose v2 CLI
plugin to `/usr/local/lib/docker/cli-plugins/docker-compose`, because Debian
bookworm has no `docker-compose-v2` package. Because cloud-init runs `apk
upgrade` on boot, the Alpine playbooks reboot the VM if modules for the running
kernel are missing so Docker starts on the upgraded kernel.

## Bootstrap on Alpine

Alpine cloud images do not have the deployment account yet. Terraform injects
the deployment public key into the image's default user
(`cloud_storage.bootstrap_user` / `dns.bootstrap_user`, normally `alpine`), which
has passwordless `doas`. Before Ansible runs,
[`scripts/bootstrap-alpine-deploy.sh`](../../scripts/bootstrap-alpine-deploy.sh):

1. waits for the guest SSH host key through the Proxmox jump host;
2. waits for cloud-init;
3. installs `sudo`, creates `access.deploy_user`, installs its key, and grants
   passwordless sudo;
4. verifies that the deployment user can run `sudo -n true`.

Ansible then locks the `alpine` user and removes its keys, but keeps the
bootstrap user allowed in `sshd` so cloud-init can restore its key during a
deployment-key rotation and the bootstrap can update the deployment user. The
bootstrap is idempotent: if the deployment user is already usable, it exits
immediately.

## Running Ansible locally

The CD workflow runs the playbooks automatically. To run one manually you need:

- network access to the Proxmox host (normally Tailscale);
- the deployment private keys in `ssh-agent`;
- the pinned Proxmox host key in `~/.ssh/known_hosts`;
- `SOPS_AGE_KEY` or `SOPS_AGE_KEY_FILE` for the secrets lookup.

```bash
export SOPS_AGE_KEY_FILE=~/.config/sops/age/keys.txt
export PROXMOX_HOST=100.119.238.101
export PROXMOX_DEPLOY_USER=deployer

eval "$(ssh-agent -s)"
ssh-add ~/.ssh/proxmox_deploy ~/.ssh/cloud_storage_deploy

# Optional: install the pinned Proxmox host key (requires the fingerprint)
PROXMOX_HOST_KEY_FINGERPRINT=... \
  bash scripts/proxmox-known-hosts.sh "${PROXMOX_HOST}" ~/.ssh/known_hosts

ansible-inventory -i ansible/inventory/proxmox.yml --graph

ansible-playbook -i ansible/inventory/proxmox.yml \
  --limit cloud_storage_hosts \
  --ssh-common-args="-o ProxyJump=${PROXMOX_DEPLOY_USER}@${PROXMOX_HOST}" \
  ansible/cloud-storage.yml
```

Use the same pattern with `dns_hosts`, `monitoring_hosts`, or
`playground_hosts`. For an Alpine guest that has never been bootstrapped, run
the bootstrap script first:

```bash
CLOUD_STORAGE_DEPLOY_SSH_KEY_FILE=~/.ssh/cloud_storage_deploy \
  bash scripts/bootstrap-alpine-deploy.sh \
  <guest-ip> <gateway> "<label>" "${PROXMOX_DEPLOY_USER}" alpine
```

The script also needs `PROXMOX_HOST` and `PROXMOX_DEPLOY_USER` to discover the
guest key through the jump host.

## Validation

```bash
ansible-lint ansible/
```

CI runs the same command with the pinned versions from
`.github/versions.env`. The Ansible community package includes the
`community.docker`, `community.sops`, `ansible.posix`, and `ansible.builtin`
collections used here.

## Adding a host

See [Add a VM or LXC](add-host.md#4-add-an-ansible-inventory-group-and-playbook)
for the inventory group, playbook, and deployment wiring.

## Related

- [Terraform](terraform.md) for the resources Ansible configures.
- [Docker](docker.md) for the stacks Ansible deploys.
- [CI/CD](ci-cd.md#4-deploy-workloads-with-ansible) for the exact order used by
  the pipeline.
- [Operations](operations.md) for keys and access.
