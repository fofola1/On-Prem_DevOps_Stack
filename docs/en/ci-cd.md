# CI/CD

Three GitHub Actions workflows automate validation and deployment. This page
explains how they work. For the first run, see
[Getting started](getting-started.md#5-trigger-the-first-deployment).

| Workflow | File | Trigger | Purpose |
| --- | --- | --- | --- |
| **CI - Validate** | `.github/workflows/ci.yml` | Push to `main`; called by pull requests. | Lint, validate, and preflight the Proxmox host on PRs to `main`. |
| **CI - Pull Request** | `.github/workflows/ci-pr.yml` | Pull request to `main` or `dev`. | Run the `CI - Validate` checks and Proxmox host preflight for pull requests. |
| **CD - Deploy to Proxmox** | `.github/workflows/deploy.yml` | Successful `CI - Validate` run on `main`; manual `workflow_dispatch`. | Plan, apply, and deploy. |

Pinned tool versions are in [`.github/versions.env`](../../.github/versions.env).

## CI - Validate

`ci.yml` is a reusable workflow. Pushes to `main` run it directly, while
`ci-pr.yml` calls it for pull requests. Keeping the pull-request caller under a
different workflow name prevents `workflow_run` in CD from matching PR runs, so
deployments are not attributed to feature or `dev` branches.

CI runs independent jobs in parallel:

| Job | Checks |
| --- | --- |
| Terraform Lint & Validate | `terraform fmt -check -recursive`, `terraform init -backend=false`, `terraform validate`. |
| Infra Config Schema | Validates `config/infra.yaml` against `config/infra.schema.json` with [check-jsonschema](https://github.com/python-jsonschema/check-jsonschema). |
| Workflow Lint | Lints the workflows with [actionlint](https://github.com/rhysd/actionlint). |
| Ansible Lint | Runs [ansible-lint](https://ansible.readthedocs.io/projects/lint/) on `ansible/`. |
| Docker Compose Validation | Runs `docker compose config --quiet` on every `compose.yml` and `docker-compose*.yml` under `docker/`. |
| ShellCheck | Runs [`scripts/validate-layout.sh`](../../scripts/validate-layout.sh) and [shellcheck](https://www.shellcheck.net/) on the root scripts and `scripts/*.sh`. |
| Proxmox Host Preflight | Defined directly in `ci-pr.yml` (so its required check name is exactly `Proxmox Host Preflight`). Only for same-repository PRs targeting `main`: decrypts secrets, connects to Tailscale, and runs `scripts/check-proxmox-host.sh` to verify the API token's `Mapping` privileges and, when `virtiofs_shares` is enabled, the `/tank` ZFS mount and host directories. |

CI has read-only repository permissions. The lint jobs do not need secrets and
do not touch Proxmox. The preflight job uses the same `SOPS_AGE_KEY`,
Tailscale, and Proxmox credentials as CD; fork PRs skip it because repository
secrets are not available to them.

Run the same checks locally with the commands in
[Contributing](contributing.md#local-validation).

## CD - Deploy to Proxmox

Deployment is triggered by a successful `CI - Validate` run on `main` through
the `workflow_run` event, so CD does not start in parallel with CI. Manual
`workflow_dispatch` runs are still available.

> [!IMPORTANT]
> `workflow_run` is evaluated from the workflow file on the repository's
> default branch (`dev`). Merge changes to `deploy.yml` into `dev` before
> merging them into `main` for the trigger to take effect.
>
> To make the deeper PR check mandatory before merging into `main`, protect
> `main` with a ruleset or branch protection rule that requires pull requests
> and the `Proxmox Host Preflight` status check (plus the lint checks).

```mermaid
flowchart LR
    A["detect-changes"] --> B["1. Terraform Plan"]
    B --> C["2. Terraform Apply"]
    C --> D["3. Deploy workloads with Ansible"]
    A -.->|no Terraform change| D
```

### Inputs

| Input | Required | Meaning |
| --- | --- | --- |
| `force_deploy` | yes, default `false` | Run every stage even when change detection finds no matching files. |

The workflow uses the `prod` GitHub environment for the apply and deploy jobs,
so you can add protection rules or required reviewers there.

### 1. Detect changes

[`dorny/paths-filter`](https://github.com/dorny/paths-filter) compares the
deployed `main` commit with its first parent (the previous `main` revision for
merge and squash commits), because `workflow_run` does not expose
`github.event.before`. The filters are:

| Output | Paths |
| --- | --- |
| `terraform` | `terraform/**`, `config/**`, `report-proxmox-state.conf`, `.github/versions.env`, the setup scripts, and the state-reporting scripts. |
| `cloud_storage` | `ansible/cloud-storage.yml`, `docker/cloud-storage/**`, `scripts/bootstrap-alpine-deploy.sh`, and the shared deploy inputs. |
| `monitoring` | `ansible/monitoring.yml`, `docker/monitoring/**`, and the shared deploy inputs. |
| `playground` | `ansible/playground.yml` and the shared deploy inputs. |
| `dns` | `ansible/dns.yml`, `ansible/templates/**`, `docker/dns/**`, `scripts/bootstrap-alpine-deploy.sh`, and the shared deploy inputs. |

The shared deploy inputs are `ansible/inventory/**`, `config/**`,
`.github/actions/**`, `scripts/proxmox-known-hosts.sh`,
`scripts/wait-for-proxmox-guest-key.sh`, and `scripts/deploy-workloads.sh`.
The workflow combines the host filters into a `hosts` output. A `terraform`
change or `force_deploy` selects all four hosts; otherwise only matching hosts
are included. When you add a host, add its own filter and include it in the
`hosts` step; see [Add a VM or LXC](add-host.md#6-wire-the-host-into-the-cd-workflow).

### 2. Terraform plan

Runs when `terraform` is true or `force_deploy` is enabled.

1. `load-secrets` decrypts `config/secrets.enc.yaml`, exports the R2 and
   Proxmox credentials, writes the SSH keys, and starts `ssh-agent`.
2. `connect-proxmox` joins Tailscale with the `tag:proxmox-ci` tag, installs the
   pinned host key, and verifies SSH access.
3. `terraform init -backend-config=backend.hcl` and `terraform plan -out=tfplan`
   run in `terraform/`.
4. The plan is encrypted with `sops --input-type binary` to the age recipient in
   `.sops.yaml`. The plaintext plan is deleted.
5. `terraform/tfplan.enc` is uploaded as the `terraform-plan` artifact with a
   one-day retention.

### 3. Terraform apply

Runs after a successful plan. It downloads the artifact, decrypts it with
`SOPS_AGE_KEY`, initializes the same backend, and runs
`terraform apply -auto-approve tfplan`. It never re-plans, so the reviewed plan
is the plan that is applied. The job uses the `prod` environment.

### 4. Deploy workloads with Ansible

The deploy job runs when:

- the apply job succeeded, or Terraform was skipped because nothing relevant
  changed; and
- `hosts` is not empty.

It resolves host addresses from `config/infra.yaml`, then runs
[`scripts/deploy-workloads.sh`](../../scripts/deploy-workloads.sh) for the
selected hosts in parallel. Each host runs its own sequence:

- Cloud Storage VM: `scripts/bootstrap-alpine-deploy.sh`, `wait_for_connection`,
  and `ansible/cloud-storage.yml`.
- Monitoring LXC: `scripts/wait-for-proxmox-guest-key.sh`,
  `wait_for_connection`, and `ansible/monitoring.yml`.
- Playground VM: the same sequence and `ansible/playground.yml`.
- DNS VM: the bootstrap, connection check, and `ansible/dns.yml`.

Each host writes to its own log; the script prints every log and fails the step
if any host failed, after waiting for the others to finish.

All Ansible commands use the Proxmox host as an SSH jump host:

```bash
--ssh-common-args="-o ProxyJump=${PROXMOX_DEPLOY_USER}@${PROXMOX_HOST}"
```

The bootstrap script creates the deployment account on the Alpine VMs from the
image's default user. The Debian-based guests already have a usable cloud-init
account (`root` for the LXC, `debian` for the playground VM).

## Composite actions

| Action | Purpose |
| --- | --- |
| `.github/actions/load-secrets` | Installs `yq` and `sops`, decrypts the secrets file, masks values, exports environment variables, writes SSH keys, and starts `ssh-agent`. |
| `.github/actions/connect-proxmox` | Joins Tailscale, installs the pinned host key, and verifies the deployment SSH login. |
| `.github/actions/setup-ansible` | Installs the pinned Python, Ansible, `ansible-lint`, `passlib`, and `bcrypt` versions with pip caching. |

## Secrets in the pipeline

| Stage | How it reads credentials |
| --- | --- |
| Terraform | `carlpett/sops` data source plus environment variables exported by `load-secrets` (`PROXMOX_VE_API_TOKEN`, `AWS_ACCESS_KEY_ID`, `AWS_SECRET_ACCESS_KEY`). |
| Ansible | `community.sops.sops` lookup in each playbook. |
| DNS stack | Ansible renders a mode-`0600` `.env` on the VM with the Cloudflare token and ACME email. |

No credential is copied into a workflow file. See
[Configuration](configuration.md#github-secrets-and-variables) for the full
secret list.

## Manual deployment

1. Open **Actions → CD - Deploy to Proxmox → Run workflow**.
2. Select the branch (normally `dev` for day-to-day work).
3. Enable `force_deploy` if you want every stage to run.
4. Start the run.

A push to `main` triggers CI, and the deployment starts automatically after
that CI run succeeds. A push to `dev` does not deploy; use the manual run from
`dev`.

## Related

- [Terraform](terraform.md) for the resources being planned.
- [Ansible](ansible.md) for the playbooks being run.
- [Operations](operations.md) for state and secrets.
- [Troubleshooting](troubleshooting.md) for failed runs.
