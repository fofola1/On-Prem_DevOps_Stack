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

`cloud_storage.storage.virtiofs_shares` is `true` in `config/infra.yaml`, so
`/tank/immich` and `/tank/filebrowser` are virtiofs mounts of directories on the
Proxmox `tank` ZFS pool rather than files on the 64 GiB VM disk. The VM disk
holds the OS, container images, and the `immich-postgres` Docker volume.

- `./prepare-proxmox.sh` creates `/tank/immich`, `/tank/filebrowser`,
  `/tank/filebrowser/folder`, and `/tank/filebrowser/data` on the Proxmox host.
- Terraform creates the `immich` and `filebrowser` directory mappings and
  attaches matching `virtiofs` devices to the Cloud Storage VM.
- `ansible/cloud-storage.yml` loads the `virtiofs` module, mounts the shares at
  those paths, and creates the FileBrowser config inside the mounted data.

Set `virtiofs_shares: false` only to keep `/tank` on the VM's own disk. Changing
the setting requires a Terraform apply and a new Ansible run.

On the first deployment after switching an existing VM from local disk to
virtiofs, the playbook stops the Compose stack, copies files under `/tank` into
the shares, and moves the old local directories to
`/var/lib/onprem/virtiofs-migration-backup` on the VM. Verify the data after
deployment, then delete that backup directory to free space on the VM disk. If
both a local path and its host share contain files, migration refuses to
overwrite and fails for manual reconciliation.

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
- **Virtiofs mount missing:** run `./prepare-proxmox.sh` to create the `/tank`
  directories and Mapping privileges, keep
  `cloud_storage.storage.virtiofs_shares` set to `true`, then redeploy.
- **Virtiofs migration refuses to overwrite:** both the VM-local `/tank` path
  and its host share contain files. Back up both, move one aside or copy
  manually, then rerun the playbook.
- **Cannot reach the UI:** check the VM address in `config/infra.yaml` and the
  port mapping in `docker/cloud-storage/compose.yml`.

More in [Troubleshooting](troubleshooting.md).

## Related

- [Docker](docker.md#cloud-storage-stack)
- [Configuration](configuration.md#cloud_storage)
- [DNS](dns.md)
- [Operations](operations.md#backups)
