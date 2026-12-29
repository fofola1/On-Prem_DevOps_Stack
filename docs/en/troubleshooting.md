# Troubleshooting

Where to look when a validation job or deployment fails. Commands assume you
know the host addresses from `config/infra.yaml`.

## Workflow failures

| Symptom | Check | Fix |
| --- | --- | --- |
| CI fails on `config/infra.yaml` | `check-jsonschema --schemafile config/infra.schema.json config/infra.yaml` | Fix the value or update the schema; see [Add a VM or LXC](add-host.md#2-extend-configinfraschemajson). |
| Terraform validation fails | `terraform -chdir=terraform fmt -check -recursive` and `validate` | Run `terraform fmt -recursive`; fix provider or lookup errors. |
| `SOPS_AGE_KEY is not set` | Repository secret `SOPS_AGE_KEY` | Add the repository secret; see [Getting started](getting-started.md#2-fill-in-the-setup-credentials). |
| `config/secrets.enc.yaml is missing` | File committed on the branch | Commit the encrypted file from setup. |
| A stage did not run after a push | Change detection filters | Check the `detect-changes` output and [CI/CD](ci-cd.md#1-detect-changes). Run manually with `force_deploy`. |
| Tailscale connection fails | OAuth client can tag `tag:proxmox-ci`; `proxmox.host` is reachable on the tailnet | Fix the OAuth client or host address. |
| Terraform state lock | A previous apply was interrupted | Wait for it to clear; use `terraform force-unlock` only after confirming no apply is running. |

## SSH and host keys

| Symptom | Cause | Fix |
| --- | --- | --- |
| `Host key verification failed` or fingerprint mismatch | `config/ssh/known_hosts` does not match the encrypted fingerprint | After a legitimate key rotation, rerun `./prepare-proxmox.sh` and commit `config/ssh/known_hosts` and the encrypted fingerprint. |
| Cannot SSH to the Proxmox host | Root SSH is disabled by design | Log in as `access.admin_user` with a committed key. For `./prepare-proxmox.sh` reruns use `admin@<host>`; use the Proxmox console with the root password if passwordless sudo is not configured yet. |
| Cannot SSH to a VM | Deployment key not in `ssh-agent`, wrong user, or guest key missing | Use `ssh -vvv -J deployer@<proxmox-host> deployer@<guest-ip>`; add the deployment key to `ssh-agent`. |
| Bootstrap user fails | Image default user differs from `bootstrap_user`, or passwordless `doas` is missing | Verify the image profile; check `cloud_storage.bootstrap_user` / `dns.bootstrap_user`. |
| `Permission denied (publickey)` for `deployer` | Bootstrap did not run or its key was rotated without updating the host | Rerun `scripts/bootstrap-alpine-deploy.sh` through the CD workflow or locally. |

See [Operations](operations.md#access-model) for the full access model.

## Cloud-init and packages

The pipeline waits for cloud-init but reports its status instead of failing
immediately. Ansible prints `cloud-init status --long` before package tasks.

| Symptom | Cause | Fix |
| --- | --- | --- |
| Cloud-init reports `status: error` | Static network has no DNS or no route to the gateway | Check the Ansible job output; verify `cloud_storage.network.gateway` in `config/infra.yaml`. |
| `Failed to update the package cache` or `apk` times out | VM cannot reach the gateway or listed resolvers | Check `ip route` and `/etc/resolv.conf`; Ansible rewrites resolvers to gateway plus `1.1.1.1`. Fix the gateway in `config/infra.yaml`. |
| Docker fails with `Failed to initialize nft: Protocol not supported` or missing kernel modules | Cloud-init upgraded the kernel package but the VM still runs the old kernel | Rerun the playbook; it detects the missing `/lib/modules/<running-kernel>` and reboots the VM. |
| Bootstrap `apk add sudo` fails after retries | No DNS/egress during bootstrap | Fix gateway/DNS; rerun the workflow. |
| `Permission check failed (..., SDN.Use)` | Missing SDN ACL from setup | Rerun `./prepare-proxmox.sh` from a machine that can reach the host. |
| `Permission check failed (..., Mapping.Use)` | Missing directory mapping privileges from setup | Rerun `./prepare-proxmox.sh` to update the API role and `/mapping/dir` ACL. |

## Terraform and Proxmox

| Symptom | Cause | Fix |
| --- | --- | --- |
| `VM already exists` | A guest with the configured VMID exists outside state | Import it into state or choose a different ID. |
| `ZFS pool` creation failed | Drive missing or wrong device in `proxmox.zfs.drives` | Fix the list in `config/infra.yaml` and rerun `./prepare-proxmox.sh`; data on those drives is wiped. |
| Storage cannot `import` the cloud image | `image_datastore` content types lack `import` | Rerun the setup script; it enables `import` when needed. |
| `image checksum` mismatch | Wrong checksum/algorithm or changed upstream image | Update the profile with the published checksum; see [Add a VM image](add-image.md). |
| Template VMID collision | Profile `vm_id` already in use | Choose an unused VMID in `terraform/templates/<name>.yaml`. |
| Plan wants to replace a VM | Immutable field changed (template, disk, clone inputs) | Review the plan; back up first. See [Add a VM image](add-image.md#3-plan-and-deploy). |
| Terraform cannot authenticate to Proxmox | `proxmox_api_token_id`/`secret` or token permissions | Rotate or recreate the token; verify `PROXMOX_VE_API_TOKEN` is exported. |
| R2 backend init fails | Wrong R2 keys or bucket/permissions | Verify `terraform_s3_*` keys and bucket `tfstate` in `terraform/backend.hcl`. |

## Ansible

| Symptom | Cause | Fix |
| --- | --- | --- |
| `ansible` cannot decrypt secrets | `SOPS_AGE_KEY` not set for a local run | Export `SOPS_AGE_KEY_FILE` or `SOPS_AGE_KEY`. |
| `THE TASK INCLUDED A FILE WITH SECRETS` / `no_log` | Expected on secret tasks | Check the task output only when needed; values are masked. |
| `sshd -t` fails | Config syntax error in `/etc/ssh/sshd_config.d/10-onprem.conf` | Open the file on the guest; the playbook validates before reloading. |
| `docker compose` not found | Compose plugin missing on Debian | Confirm `/usr/local/lib/docker/cli-plugins/docker-compose` is executable or rerun the playbook. |
| Playbook cannot connect to LXC | Guest host key not yet scanned | `scripts/wait-for-proxmox-guest-key.sh` scans through the jump host; check that it ran before `wait_for_connection`. |

## Docker services

| Symptom | Where to check | Fix |
| --- | --- | --- |
| A container keeps restarting | `cd <deploy path> && docker compose ps` and `logs <service>` | Fix the configuration, secrets, or permissions, then rerun the playbook/workflow. |
| Immich database migration fails | `docker compose logs immich-database immich` | Ensure the database is healthy and the volume is writable. |
| FileBrowser cannot write | Ownership of `/tank/filebrowser/folder` and `/tank/filebrowser/data` | Set ownership to `1000:1000`; rerun the Cloud Storage playbook. |
| Immich/FileBrowser shows only ~60 GB free | `/tank` is still on the 64 GiB VM disk because `virtiofs_shares` is `false` or the shares are not mounted | Set `cloud_storage.storage.virtiofs_shares: true`, rerun `./prepare-proxmox.sh`, apply Terraform, and deploy with Ansible. |
| Virtiofs shares missing | `mount | grep virtiofs` on the VM | Rerun `./prepare-proxmox.sh` to create the `/tank` directories and Mapping privileges, keep `cloud_storage.storage.virtiofs_shares: true`, and redeploy. |
| `docker compose config` fails in CI | Compose syntax or missing variable | Run `docker compose -f docker/<stack>/compose.yml config` locally. |
| DNS stack `.env` missing | Mode `0600` file in `dns.deploy.path` | Rerun `ansible/dns.yml`; it renders the file from SOPS. |
| Monitoring stack does not start | LXC feature flags | Confirm `nesting = true` on the container in Proxmox. |

## DNS and TLS

| Symptom | Cause | Fix |
| --- | --- | --- |
| Traefik `acme` errors | `cf_dns_api_token` missing, invalid, or missing `Zone:DNS:Edit` / `Zone:Zone:Read` | Rotate the token, update SOPS, redeploy; see [DNS](dns.md#1-a-cloudflare-api-token-for-your-zone). |
| `NXDOMAIN` for local names | Client is not using the DNS VM, or AdGuard rewrites are missing | Point DHCP DNS at the DNS VM; verify `nslookup <name> <dns-ip>`. |
| Certificate warning in browser | Certificate not issued yet or wrong domain | Check `docker compose logs traefik`; confirm the domain matches `dns.domain` in `config/infra.yaml` and the static Traefik files. |
| AdGuard UI unreachable | Port mapping or container crash | Check `docker compose ps` and logs; open `http://<dns-ip>:3000`. |
| AdGuard blocks the VM's own DNS | N/A | The DNS VM uses public resolvers for itself; do not change `/etc/resolv.conf` on the DNS VM to point at AdGuard. |
| Changing `dns.domain` breaks routing | Domain is static in Traefik config and the AdGuard template | Update `docker/dns/traefik/traefik.yml`, `dynamic.yml`, and the AdGuard template together. |

## Monitoring

| Symptom | Check | Fix |
| --- | --- | --- |
| Grafana has no data | Prometheus targets at `http://<monitoring-ip>:9090/targets` | Ensure `uptime-kuma` target is up and the datasource URL is `http://prometheus:9090`. |
| Uptime Kuma has no monitors | `docker compose logs kuma-setup` in `/opt/monitoring` | The one-shot container must exit successfully; re-run the monitoring playbook. |
| Grafana admin login fails | `GF_SECURITY_ADMIN_USER`/`PASSWORD` from `.env` | The user defaults to `admin`, password to `admin`; set `monitoring_grafana_admin_password` and redeploy. |
| Kuma asks for login | `disableAuth` setting | Provisioning sets it; check the setup container ran against the same `kuma-data` volume. |

## Recovery

- **Locked out of SSH:** use the Proxmox console/noVNC with the root password
  (from `vm_root_password_hash`) or the administrator key. Root SSH is disabled
  intentionally.
- **Failed apply:** fix the cause, commit, and rerun the workflow. Terraform
  applies the new plan; the old plan artifact is not reused.
- **Failed deploy after a successful apply:** rerun the workflow with
  `force_deploy` or run the failing playbook. The guests already exist.
- **Lost a secret:** restore the age key, or create a new key and re-encrypt
  `config/secrets.enc.yaml` with the new recipient in `.sops.yaml`; update
  `SOPS_AGE_KEY` afterward.
- **Lost Terraform state:** restore the R2 bucket version or import the
  existing guests. Do not create duplicate VMs with the same VMIDs.

## Related

- [Operations](operations.md)
- [Getting started](getting-started.md)
- [Configuration](configuration.md)
- [DNS](dns.md)
- [Monitoring](monitoring.md)
- [Add a VM or LXC](add-host.md)
