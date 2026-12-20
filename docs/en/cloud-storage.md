# Cloud storage

The `cloud-storage` VM is the main data host. It runs
[Immich](https://immich.app/) for photos and videos and
[FileBrowser Quantum](https://github.com/gtsteffaniak/filebrowser) as a web file
manager.

## Host

| Property | Value |
| --- | --- |
| Type | VM cloned from the managed Alpine template (`cloud_storage.template`). |
| ID | `cloud_storage.id` |
| Address | `cloud_storage.network.ip` |
| Size | `terraform/variables.tf` (`vm_cpu_cores`, `vm_memory_mb`, `vm_disk_gb`). |
| Stack path | `cloud_storage.deploy.path`, default `/opt/docker`. |
| Playbook | [`ansible/cloud-storage.yml`](../../ansible/cloud-storage.yml). |

The VM gets a static address and explicit DNS. Cloud-init creates the image's
default user with the deployment key; the pipeline uses it once to create the
deployment account, and Ansible then locks the image user.

## Services

| Service | Upstream | Address | Data |
| --- | --- | --- | --- |
| Immich | [immich.app](https://immich.app/) | `http://<cloud-storage-ip>:2283` | `/tank/immich` |
| FileBrowser Quantum | [github.com/gtsteffaniak/filebrowser](https://github.com/gtsteffaniak/filebrowser) | `http://<cloud-storage-ip>:8080` | `/tank/filebrowser/folder`, `/tank/filebrowser/data` |

Both are exposed directly on the VM and through Traefik at
`immich.<dns.domain>` and `files.<dns.domain>` when DNS is configured. See
[DNS](dns.md).

### Immich

The stack starts Immich, [Valkey](https://valkey.io/) as the Redis-compatible
cache, and a PostgreSQL image with the extensions Immich needs. The Immich
container runs `prisma migrate deploy` before the server starts, so the database
schema is applied automatically.

Open the web UI and complete the first-run setup to create the administrator
account. Uploads go to `/tank/immich` inside the container at
`/usr/src/app/upload`.

### FileBrowser Quantum

FileBrowser serves `/tank/filebrowser/folder` and stores its database and
configuration in `/tank/filebrowser/data`. It runs as UID/GID `1000`; the
playbook creates the paths with that ownership and writes a minimal
`data/config.yaml` if it does not exist.

Open the UI and complete the first-run setup. See the
[upstream documentation](https://github.com/gtsteffaniak/filebrowser) for the
initial credentials and configuration options.

## Storage

By default `/tank/immich` and `/tank/filebrowser` are directories on the VM's
own disk. To store them on the Proxmox ZFS pool instead:

1. Create virtiofs devices on the VM and matching shares on the Proxmox host.
2. Set `cloud_storage.storage.virtiofs_shares: true` in `config/infra.yaml`.
3. Run the deployment.

The playbook then loads the `virtiofs` module, mounts the `immich` and
`filebrowser` shares, and keeps the same paths. The repository does not create
the host-side shares; configure them on Proxmox first.

> **UID conflicts:** when the same pool is mounted from multiple guests, the
> same file can be seen with different owners. Keep the UID/GID mapping
> consistent and avoid editing the same files from two hosts.

## Deployment flow

```mermaid
sequenceDiagram
    participant CD as CD workflow
    participant TF as Terraform
    participant BS as bootstrap script
    participant AN as Ansible
    participant DK as Docker

    CD->>TF: clone template + static network
    CD->>BS: create deployer from alpine
    CD->>AN: cloud-storage.yml
    AN->>AN: users, SSH, packages, Docker
    AN->>AN: /tank paths + FileBrowser config
    AN->>DK: copy stack + docker compose up
```

## Backup

Back up:

- `/tank/immich` (the photo library);
- the `immich-postgres` Docker volume (database);
- `/tank/filebrowser/folder` and `/tank/filebrowser/data`;
- `config/secrets.enc.yaml` and the age key, so the stack can be recreated.

The Compose file sets `TZ=Etc/UTC`. If you need local time, change it in
`docker/cloud-storage/compose.yml`.

## Troubleshooting

- **FileBrowser cannot write:** verify ownership of
  `/tank/filebrowser/folder` and `/tank/filebrowser/data` is `1000:1000`.
- **Immich migration fails:** inspect `docker compose logs immich` in the deploy
  path; the database must be healthy first.
- **Virtiofs mount missing:** confirm the host shares and that
  `cloud_storage.storage.virtiofs_shares` is `true`, then rerun the playbook.
- **Cannot reach the UI:** check the VM address in `config/infra.yaml` and the
  port mapping in `docker/cloud-storage/compose.yml`.

More in [Troubleshooting](troubleshooting.md).

## Related

- [Docker](docker.md#cloud-storage-stack)
- [Configuration](configuration.md#cloud_storage)
- [DNS](dns.md)
- [Operations](operations.md#backups)
