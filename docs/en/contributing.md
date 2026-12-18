# Contributing

The executable sources (workflows, scripts, Terraform, Ansible, and Docker
files) are the source of truth. Documentation must stay in sync with them.

## Local validation

No test suite exists; the validation commands are the verification gate and
mirror CI. Install the pinned versions from
[`.github/versions.env`](../../.github/versions.env).

```bash
terraform -chdir=terraform fmt -check -recursive
terraform -chdir=terraform init -backend=false && terraform -chdir=terraform validate
check-jsonschema --schemafile config/infra.schema.json config/infra.yaml
ansible-lint ansible/
docker compose -f docker/cloud-storage/compose.yml config --quiet
docker compose -f docker/dns/compose.yml config --quiet
docker compose -f docker/monitoring/compose.yml config --quiet
bash scripts/validate-layout.sh
shellcheck scripts/*.sh prepare-proxmox.sh prepare-proxmox-remote.sh
actionlint
```

Tools and upstream links:

| Tool | Used for | Link |
| --- | --- | --- |
| Terraform | Formatting, validation, plans. | [Terraform](https://developer.hashicorp.com/terraform) |
| check-jsonschema | Validates `config/infra.yaml` against the schema. | [check-jsonschema](https://github.com/python-jsonschema/check-jsonschema) |
| Ansible / ansible-lint | Playbook linting. | [Ansible](https://docs.ansible.com/), [ansible-lint](https://ansible.readthedocs.io/projects/lint/) |
| Docker Compose | Compose file validation. | [Docker Compose](https://docs.docker.com/compose/) |
| ShellCheck | Shell script linting. | [ShellCheck](https://www.shellcheck.net/) |
| actionlint | Workflow linting. | [actionlint](https://github.com/rhysd/actionlint) |

CI runs these checks on pushes to `main` and pull requests to `main` and `dev`.
See [CI/CD](ci-cd.md#ci---validate).

## Branches and commits

- Branch from `dev` using a type prefix and a short kebab-case name:
  `feat/docs`, `fix/workflow-token-permissions`.
- Use the branch name as the pull request title.
- Keep commits small and logical, with short conventional-style messages such
  as `feat: add media VM` or `fix: rotate deployment key`.
- Do not merge through Git locally; open the PR and merge through GitHub.

## Documentation standards

### Structure

- English is the default and lives in `docs/en/`. The root `README.md` stays
  short and links into the documentation.
- Each page starts with one H1 and a short introduction.
- Use sentence case for headings and descriptive, kebab-case file names.
- Link pages to each other with relative Markdown links. Every page should
  have a **Related** section or equivalent links back to the setup, code, and
  operations pages that apply.
- Update [`docs/en/README.md`](README.md) when adding or renaming a page, and
  update the root [`README.md`](../../README.md) when a user-facing service or
  entry point changes.

### Setup and code are separate

- If a page's main purpose is setup, it explains what to edit and where. It
  does not explain the implementation, except for the configuration values that
  must be edited.
- Code pages explain how the layer works and link to setup for the values a
  reader must change.
- Avoid copying the same instructions into several pages. Link to the canonical
  page instead.

### Content

- Link software to its official site or upstream documentation, especially on
  the README and setup pages.
- Put paths, commands, identifiers, and values in backticks.
- Use fenced code blocks with a language (`bash`, `yaml`, `json`, `hcl`, `mermaid`).
- Use tables for value references, ports, and file maps.
- Values in examples come from the committed configuration; replace them with
  placeholders or note that they are examples.
- Prefer relative links over line-number anchors; they survive edits.
- Do not document credentials, private keys, or unencrypted secret values.

### Translations

English is canonical. Add a translation under `docs/<language-code>/` using an
ISO 639-1 code, copy the same file names, and register it in
[`docs/README.md`](../README.md) and the language section of
[`docs/en/README.md`](README.md). Keep identifiers, commands, paths, and code
blocks in English. See the [language policy](../README.md#adding-a-language).

## Adding a host or service

Follow [Add a VM or LXC](add-host.md) and update the docs table and component
index in the same change. For a new cloud image, see
[Add a VM image](add-image.md).
