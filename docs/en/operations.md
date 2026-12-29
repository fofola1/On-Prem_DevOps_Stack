# Operations

Day-to-day access, credential rotation, Terraform state, storage, backups, and
recovery. Use [Troubleshooting](troubleshooting.md) for specific failure
messages and [Configuration](configuration.md) for the value reference.

## Access model

SSH is key-only and split by role. Root is reserved for the Proxmox console.

| Account | Where | Access |
| --- | --- | --- |
| `root` | Proxmox host and guests | Console/noVNC only. SSH root login is disabled. |
| `access.admin_user` | Proxmox host and every guest | Human administrator. Keys from `config/ssh/admin/*.pub`, full sudo (passwordless on the Proxmox host). |
| `access.deploy_user` | Proxmox host | Automation. One key from `proxmox_deploy_ssh_key`, no sudo, TCP forwarding allowed for the jump host, no TTY. |
| `access.deploy_user` | Alpine VMs and monitoring LXC | Automation. One key from `cloud_storage_deploy_ssh_key`, passwordless sudo and Docker group. |
| `root` | Monitoring LXC | Automation root login with the deployment and administrator keys. |
| `debian` | Playground VM | Debian cloud-init account with passwordless sudo. |

Administrator public keys are committed because they are public. Private keys
never enter Git. The host and VM deployment keys are separate, so rotating one
never locks out the other.

### SSH examples

```bash
# Administrator to the Proxmox host
ssh -i ~/.ssh/id_ed25519 admin@<proxmox-host>

# Administrator to a guest through the Proxmox jump host
ssh -J admin@<proxmox-host> admin@<guest-ip>

# Deployment user (automation)
ssh -i ~/.ssh/proxmox_deploy -J deployer@<proxmox-host> deployer@<guest-ip>

# Monitoring LXC
ssh -i ~/.ssh/proxmox_deploy -J deployer@<proxmox-host> root@<monitoring-ip>
```

The Proxmox host key is pinned in `config/ssh/known_hosts`; its SHA256
fingerprint is encrypted in `config/secrets.enc.yaml`. CI installs the pinned
entry before connecting. Guest host keys are ephemeral and discovered through
the authenticated Proxmox jump host.

After the first setup, rerun `./prepare-proxmox.sh` with `admin@<proxmox-host>`;
root SSH is disabled by design.

## Secrets

All credentials live in [`config/secrets.enc.yaml`](../../config/secrets.enc.yaml),
encrypted with the age recipient in `.sops.yaml`. The only GitHub secret is
`SOPS_AGE_KEY`.

### Edit a secret

```bash
sops config/secrets.enc.yaml
git add config/secrets.enc.yaml
git commit -m "chore: rotate <secret>"
git push
```

SOPS decrypts to your editor and re-encrypts on save. Never copy plaintext into
a workflow, a commit, or a document.

### Back up the age key

The age private key is normally at `~/.config/sops/age/keys.txt`. If it is
lost, every SOPS file must be re-encrypted with a new key. Back it up offline
and restrict access to it. The setup script can upload the public-key-paired
key as `SOPS_AGE_KEY`; keep the local copy even after uploading.

### Rotate keys and credentials

| Credential | Steps |
| --- | --- |
| Administrator SSH keys | Add a new `.pub` to `config/ssh/admin/`. Run `./prepare-proxmox.sh` to install it on the Proxmox host, then rerun the Ansible playbooks to update every guest. Verify the new login and remove the old `.pub`. |
| Host deployment key | Generate a new key pair. Update `proxmox_deploy_ssh_key` and `proxmox_deploy_ssh_public_key` in `config/secrets.enc.yaml`, commit, and deploy. Authorize the public key on Proxmox first if you are not using the setup script. |
| VM deployment key | Generate a new key pair. Update `cloud_storage_deploy_ssh_key` and `cloud_storage_deploy_ssh_public_key`. Terraform injects the public key into the Alpine images on the next apply (the monitoring LXC is replaced because its initialization changed); the bootstrap uses the restored bootstrap-user key to update the deployment account, then Ansible locks the bootstrap user again. |
| Proxmox API token | Create a new token or rotate the secret in Proxmox, update `proxmox_api_token_id`/`proxmox_api_token_secret`, and deploy. |
| Proxmox host key | After a legitimate host-key rotation, rerun `./prepare-proxmox.sh`; it refreshes `config/ssh/known_hosts` and `proxmox_host_key_fingerprint`. Commit both. Deployments fail closed until they match. |
| VM root password | Set `VM_ROOT_PASSWORD` in `report-proxmox-state.conf` and rerun `./prepare-proxmox.sh`, or hash it with `openssl passwd -6` and update `vm_root_password_hash` with SOPS. The hash is applied by the playbooks. |
| Tailscale OAuth client | Rotate in Tailscale, update `tailscale_oauth_client_id`/`tailscale_oauth_secret`, and redeploy. |
| R2 state credentials | Rotate the API token in Cloudflare, update `terraform_s3_access_key_id`/`terraform_s3_secret_access_key`, and redeploy. Keep the old key until a plan succeeds. |
| Cloudflare DNS token | Rotate in Cloudflare, update `cf_dns_api_token`, and redeploy the DNS stack. |
| AdGuard admin password | Change `adguard_admin_password` with SOPS and redeploy. The playbook renders a new bcrypt hash. |
| Grafana admin password | The playbook defaults `monitoring_grafana_admin_password` to `admin`. Set it with `-e` for a local playbook run, or add it to the secrets file and read it in `ansible/monitoring.yml` before exposing Grafana. |

### Security notes

- Immich's Compose file contains fixed database credentials for a
  self-contained stack. Change them if the host is exposed beyond a trusted
  network.
- Uptime Kuma's login is disabled by provisioning so the pre-seeded monitors
  work without browser setup. Keep port `3001` internal or add
  authentication.
- Grafana's default admin password is `admin` unless
  `monitoring_grafana_admin_password` is set.
- `SOPS_AGE_KEY` is the root of the secret store. Protect it with repository
  access controls and an offline backup.

## Terraform state

State lives in a private Cloudflare R2 bucket through the S3 backend configured
in [`terraform/backend.hcl`](../../terraform/backend.hcl). The bucket, state key,
endpoint, and S3 compatibility flags are committed; only the R2 access key pair
is secret.

The plan and apply jobs both run `terraform init -backend-config=backend.hcl`.
The plan is encrypted with SOPS (`--input-type binary`) to the age recipient in
`.sops.yaml`, uploaded as a one-day artifact, decrypted in the apply job, and
applied without re-planning. A plaintext plan never leaves a runner.

Terraform's SOPS data source marks values sensitive in CLI output, but decrypted
values are stored in state. The R2 bucket therefore contains the credentials
from `config/secrets.enc.yaml`. Restrict bucket access to the deployment
identity and administrators.

Never mirror state to a git branch in this public repository. If you need a
local check:

```bash
export AWS_ACCESS_KEY_ID=...
export AWS_SECRET_ACCESS_KEY=...
terraform -chdir=terraform init -backend-config=backend.hcl
terraform -chdir=terraform state list
```

### State recovery

If state is lost, the R2 versioning/lifecycle policy is the recovery path.
Enable bucket versioning if it is not already on. If a resource was removed
from state but still exists on Proxmox, import it before applying:

```bash
terraform -chdir=terraform import proxmox_virtual_environment_vm.cloud_storage <node>/<vm-id>
```

Check the provider documentation for the exact import ID of the resource. Never
delete the bucket or force-unlock state during a running apply.

## ZFS pool

The setup script creates a pool named `tank` from `proxmox.zfs.drives` and
`proxmox.zfs.raid_level`:

- `raidz1`, `raidz2`, `mirror`, or `none`.
- The drives are listed in the confirmation prompt and checked on the host
  before anything is changed.
- Creating the pool wipes the listed drives; growing it wipes only the added
  drives, while existing members are left untouched.
- Creation is idempotent: if `tank` exists, the script adds drives from the list
  that are not yet pool members with `zpool add -f tank <device>`.
- Leave `drives` empty or remove `zfs` on a single-disk server where Proxmox and
  data share a disk.

The setup script is the only place that creates or grows the pool. CI does not
manage ZFS. Rerun `./prepare-proxmox.sh` from a machine that can reach the host
after editing the drive list.

The same script creates `/tank/immich`, `/tank/filebrowser`,
`/tank/filebrowser/folder`, and `/tank/filebrowser/data` when
`cloud_storage.storage.virtiofs_shares` is `true`. The Cloud Storage VM mounts
them over virtiofs so application data lives on the ZFS pool, not the VM disk.

## Backups

No backup job is implemented in this repository. Decide and document a backup
policy for:

| Item | Why |
| --- | --- |
| Age private key and `config/secrets.enc.yaml` | Without them the deployment cannot be decrypted or reproduced. |
| Terraform state bucket | Tracks every VM, LXC, and template; loss requires import or rebuild. |
| `/tank/immich` | Immich library and uploads. |
| `immich-postgres` Docker volume | Immich database. |
| `/tank/filebrowser/folder` and `/tank/filebrowser/data` | Files and FileBrowser configuration/database. |
| `traefik-acme` volume | ACME account and certificate; can be reissued, but backup avoids rate limits. |
| `adguard-work` and `adguard/conf` | AdGuard query data and configuration. |
| `grafana-data`, `prometheus-data`, `kuma-data` | Dashboards, metrics history, and monitor configuration. |

Back up Docker volumes with `docker run --rm` and a tar archive, or use the
storage's snapshot feature. Test a restore before relying on a backup.

## Routine deployments

1. Create a `feat/<short-name>` or `fix/<short-name>` branch from `dev`.
2. Make the change and run the validation commands in
   [Contributing](contributing.md#local-validation).
3. Open a pull request against `dev` or `main`.
4. After review and merge to `main`, CD runs once CI succeeds; you can also run
   the CD workflow with `force_deploy` from the desired branch.

The pipeline runs Terraform plan, apply, and the Ansible deploy job. Only paths
listed in the change filters trigger the corresponding stage; see
[CI/CD](ci-cd.md).

### Rolling back

Revert the commit on a new branch and let the pipeline run. Terraform may
destroy resources that were removed from configuration or replace a VM when an
immutable argument changes. Back up data and review the plan before reverting a
change that alters a VM or disk.

## Related

- [Troubleshooting](troubleshooting.md)
- [Configuration](configuration.md)
- [Getting started](getting-started.md)
- [CI/CD](ci-cd.md)
