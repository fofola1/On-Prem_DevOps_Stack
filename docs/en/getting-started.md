# Getting started

This page walks through the first deployment: prepare the Proxmox host, create
the encrypted secrets, and let GitHub Actions build the VMs and deploy the
services. For how the components and layers fit together, see
[Architecture](architecture.md).

> **Before you start:** `./prepare-proxmox.sh` creates the ZFS pool from the
> drives in `config/infra.yaml`. Those drives are wiped. Check the list before
> confirming the prompt.

## Prerequisites

### Accounts and network

- A [Proxmox VE](https://www.proxmox.com/en/proxmox-virtual-environment/overview)
  host reachable over SSH as `root` for the first setup (password or an
  existing key). Later reruns use the administrator account over SSH.
- A [Tailscale](https://tailscale.com/) account with an OAuth client that can
  create nodes tagged `tag:proxmox-ci`.
- A GitHub repository with Actions enabled.
- A [Cloudflare](https://www.cloudflare.com/) account with:
  - an R2 bucket for Terraform state (the default configuration expects a
    bucket named `tfstate`);
  - an R2 API token with object read/write access;
  - an API token for DNS-01 certificates (see [DNS](dns.md#1-a-cloudflare-api-token-for-your-zone)).
- At least one administrator SSH public key.

### Local tools

Install the tools used by the setup and validation steps:

| Tool | Used for | Link |
| --- | --- | --- |
| `ssh`, `ssh-keygen` | Connecting to Proxmox and managing keys. | [OpenSSH](https://www.openssh.com/) |
| `openssl` | Hashing the VM root password. | [OpenSSL](https://www.openssl.org/) |
| `sops` | Encrypting `config/secrets.enc.yaml`. | [SOPS](https://github.com/getsops/sops) |
| `age-keygen` | Creating the age key that decrypts the secrets. | [age](https://github.com/FiloSottile/age) |
| `gh` | Uploading the `SOPS_AGE_KEY` repository secret. | [GitHub CLI](https://cli.github.com/) |
| `terraform` | Optional local validation and plan. | [Terraform](https://developer.hashicorp.com/terraform/install) |
| `ansible` | Optional local playbook runs. | [Ansible](https://docs.ansible.com/ansible/latest/installation_guide/) |
| `shellcheck`, `ansible-lint`, `actionlint` | Optional local validation. | See [Contributing](contributing.md). |

Pinned versions used by CI are in `.github/versions.env`.

## 1. Prepare the repository

1. Fork or clone the repository and switch to the branch you deploy from.
   `main` triggers the CD workflow; `dev` is used for development and manual
   deployments.
2. Put at least one administrator public key in `config/ssh/admin/`:

   ```bash
   cp ~/.ssh/id_ed25519.pub config/ssh/admin/
   ```

   Multiple `*.pub` files are supported. They are installed on the Proxmox host
   and on every VM for the `access.admin_user` account.

3. Review [`config/infra.yaml`](../../config/infra.yaml). At minimum, set:
   - `proxmox.node` and `proxmox.host`;
   - `proxmox.zfs.drives` and `proxmox.zfs.raid_level`;
   - `cloud_storage.id`, `cloud_storage.network`, and `cloud_storage.template`;
   - the `playground`, `monitoring`, and `dns` blocks.

   The full field reference is in [Configuration](configuration.md).

## 2. Fill in the setup credentials

```bash
cp report-proxmox-state.conf.example report-proxmox-state.conf
```

Edit `report-proxmox-state.conf` and fill in:

| Value | Where to get it |
| --- | --- |
| `TS_OAUTH_CLIENT_ID`, `TS_OAUTH_SECRET` | Tailscale admin console → **Settings → OAuth clients**. |
| `GITHUB_PROXMOX_DEPLOY_KEY_PATH`, `GITHUB_CLOUD_STORAGE_DEPLOY_KEY_PATH` | Paths to two SSH private keys, or `generate` to create temporary Ed25519 keys. |
| `TF_STATE_S3_KEY_ID`, `TF_STATE_S3_KEY_SECRET` | Cloudflare R2 API token. |
| `CF_DNS_API_TOKEN` | Cloudflare API token with `Zone:DNS:Edit` on your zone. |
| `ADGUARD_ADMIN_PASSWORD` | A strong password for the AdGuard Home admin UI. |

`report-proxmox-state.conf` is gitignored because it contains credentials.
Never commit it. If it is missing, the setup script copies the example file for
you.

The script also reads `VM_ROOT_PASSWORD` from this file when it is set. If it is
not set, it prompts once and stores only the hash in the encrypted secrets file.

## 3. Run the host setup

```bash
./prepare-proxmox.sh
```

The script:

1. Creates or validates the age key at `~/.config/sops/age/keys.txt` and checks
   that it matches the recipient in `.sops.yaml`.
2. Asks you to review `config/infra.yaml` and `report-proxmox-state.conf`, then
   shows the ZFS drives that will be used.
3. Connects to Proxmox as `root` (or as the administrator for reruns, using
   passwordless sudo) and creates:
   - the administrator account with the keys from `config/ssh/admin/`;
   - the deployment account with no sudo, used only as an SSH jump host;
   - a Proxmox API token for `access.deploy_api_user`;
   - the `tank` ZFS pool, or adds new drives to an existing pool;
   - the `/tank` directories shared with the Cloud Storage VM over virtiofs;
   - optional Wake-on-LAN and Tailscale configuration.
4. Collects the host state, pins the Proxmox SSH host key, and writes
   `config/secrets.enc.yaml` with the age recipient from `.sops.yaml`.
5. Offers to upload the age private key as the GitHub secret `SOPS_AGE_KEY`.
6. Verifies the deployment login, then disables root SSH and password
   authentication on the host. The administrator gets passwordless sudo so
   future reruns can connect as `<admin>@<host>` without root SSH.

Back up the age key. Without it, every SOPS file must be re-encrypted.

## 4. Commit the encrypted secrets

```bash
git add config/secrets.enc.yaml config/ssh/known_hosts
git commit -m "chore: update deployment secrets"
git push
```

`config/secrets.enc.yaml` is safe to commit; it is encrypted. The plaintext
`report-proxmox-state.conf` stays local. Push to `main`, or push the branch and
start the workflow manually.

## 5. Trigger the first deployment

The CD workflow starts automatically after a successful CI run on `main`, or
manually from **Actions → CD - Deploy to Proxmox → Run workflow**. Select the
branch and enable `force_deploy` so every stage runs even when change detection
finds nothing.

The first run:

1. Downloads the selected cloud image and creates the managed Proxmox template.
2. Creates the `cloud-storage`, `playground`, and `dns` VMs and the
   `monitoring` LXC.
3. Bootstraps the deployment account on the Alpine VMs.
4. Runs the Ansible playbooks and starts the Compose stacks.

A first run can take 30–60 minutes because it downloads images and pulls
container images. Later runs are incremental.

## 6. Verify

### Services

| Check | Expected |
| --- | --- |
| `http://<cloud-storage-ip>:2283` | Immich starts and shows its first-run setup. |
| `http://<cloud-storage-ip>:8080` | FileBrowser Quantum loads. |
| `http://<dns-ip>:3000` | AdGuard Home admin UI. |
| `http://<monitoring-ip>:3000` | Grafana login. |
| `http://<monitoring-ip>:3001` | Uptime Kuma status page. |
| `http://<monitoring-ip>:9090` | Prometheus UI. |

### DNS and HTTPS

After pointing a LAN client at the DNS VM (see [DNS](dns.md#3-lan-dns-point-clients-at-adguard)):

```bash
nslookup immich.home.rehacek.dev 10.10.10.33
curl -v https://immich.home.rehacek.dev
curl -v https://grafana.home.rehacek.dev
curl -v https://uptime.home.rehacek.dev
```

The hostnames depend on `dns.domain` and the routers in
`docker/dns/traefik/dynamic.yml`. Replace `home.rehacek.dev` with your domain.

### Workflow

Both **CI - Validate** and **CD - Deploy to Proxmox** should be green in the
Actions tab. If a stage fails, see [Troubleshooting](troubleshooting.md).

## Next steps

- Read [Configuration](configuration.md) before changing addresses, sizes, or
  secrets.
- Read [Operations](operations.md) for SSH access, key rotation, and recovery.
- Use [Add a VM or LXC](add-host.md) to extend the stack.
