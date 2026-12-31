# CI/CD

**Jazyk / Language:** [English](../en/ci-cd.md) · Čeština

Tři workflow GitHub Actions automatizují validaci a nasazení. Tato stránka
vysvětluje, jak fungují. Pro první běh viz
[Začínáme](getting-started.md#5-spuštění-prvního-nasazení).

| Workflow | Soubor | Spouštěč | Účel |
| --- | --- | --- | --- |
| **CI - Validate** | `.github/workflows/ci.yml` | Push do `main`; voláno pull requesty. | Lint, validace a preflight Proxmox hostitele u PR do `main`. |
| **CI - Pull Request** | `.github/workflows/ci-pr.yml` | Pull request do `main` nebo `dev`. | Spustí kontroly `CI - Validate` a preflight Proxmox hostitele pro pull requesty. |
| **CD - Deploy to Proxmox** | `.github/workflows/deploy.yml` | Úspěšný běh `CI - Validate` na `main`; ruční `workflow_dispatch`. | Plán, apply a nasazení. |

Připnuté verze nástrojů jsou v [`.github/versions.env`](../../.github/versions.env).

## CI - Validate

`ci.yml` je znovupoužitelné workflow. Push do `main` ho spouští přímo, pull
requesty ho volají přes `ci-pr.yml`. Oddělený název workflow pro pull requesty
zabrání tomu, aby `workflow_run` v CD zachytil PR běhy, takže nasazení se
nepřiřadí k větvím funkce nebo `dev`.

CI spouští nezávislé joby paralelně:

| Job | Co kontroluje |
| --- | --- |
| Terraform Lint & Validate | `terraform fmt -check -recursive`, `terraform init -backend=false`, `terraform validate`. |
| Infra Config Schema | Validuje `config/infra.yaml` proti `config/infra.schema.json` pomocí [check-jsonschema](https://github.com/python-jsonschema/check-jsonschema). |
| Workflow Lint | Lintuje workflow pomocí [actionlint](https://github.com/rhysd/actionlint). |
| Ansible Lint | Spouští [ansible-lint](https://ansible.readthedocs.io/projects/lint/) na `ansible/`. |
| Docker Compose Validation | Spouští `docker compose config --quiet` na každém `compose.yml` a `docker-compose*.yml` v `docker/`. |
| ShellCheck | Spouští [`scripts/validate-layout.sh`](../../scripts/validate-layout.sh) a [shellcheck](https://www.shellcheck.net/) na skriptech v kořeni a `scripts/*.sh`. |
| Proxmox Host Preflight | Definovaný přímo v `ci-pr.yml` (aby se povinný check jmenoval přesně `Proxmox Host Preflight`). Jen pro same-repository PR do `main`: dešifruje tajné hodnoty, připojí Tailscale a spustí `scripts/check-proxmox-host.sh`, který ověří `Mapping` oprávnění API tokenu a při zapnutém `virtiofs_shares` také ZFS mount `/tank` a adresáře na hostiteli. |

CI má oprávnění k repozitáři jen pro čtení. Lint joby nepotřebují tajné hodnoty
a nedotýkají se Proxmoxu. Preflight job používá stejný `SOPS_AGE_KEY`,
Tailscale a Proxmox přihlašovací údaje jako CD; PR z forků ho přeskočí, protože
nemají přístup k tajným hodnotám repozitáře.

Stejné kontroly spustíte lokálně příkazy v
[Přispívání](contributing.md#lokální-validace).

## CD - Deploy to Proxmox

Nasazení se spouští až po úspěšném běhu `CI - Validate` na `main` přes událost
`workflow_run`, takže CD neběží paralelně s CI. Ruční `workflow_dispatch` je
stále dostupné.

> [!IMPORTANT]
> `workflow_run` se vyhodnocuje podle souboru workflow na výchozí větvi
> repozitáře (`dev`). Než změny `deploy.yml` sloučíte do `main`, musí být ve
> `dev`, aby se spouštěč aktivoval.
>
> Aby byl hlubší PR check povinný před sloučením do `main`, ochraňte `main`
> pravidly nebo branch protection s povinným pull requestem a status checkem
> `Proxmox Host Preflight` (spolu s lint checky).

```mermaid
flowchart LR
    A["detect-changes"] --> B["1. Terraform Plan"]
    B --> C["2. Terraform Apply"]
    C --> D["3. Deploy workloads with Ansible"]
    A -.->|beze změny Terraformu| D
```

### Vstupy

| Vstup | Povinný | Význam |
| --- | --- | --- |
| `force_deploy` | ano, výchozí `false` | Spustí každou fázi i tehdy, když detekce změn nenajde žádné odpovídající soubory. |

Workflow používá GitHub prostředí `prod` pro apply a deploy joby, takže zde
můžete přidat pravidla ochrany nebo povinné schvalovatele.

### 1. Detekce změn

[`dorny/paths-filter`](https://github.com/dorny/paths-filter) porovnává
nasazený commit na `main` s jeho prvním rodičem (předchozí revize `main` u
merge a squash commitů), protože `workflow_run` neobsahuje
`github.event.before`. Filtry jsou:

| Výstup | Cesty |
| --- | --- |
| `terraform` | `terraform/**`, `config/**`, `report-proxmox-state.conf`, `.github/versions.env`, skripty nastavení a skripty pro report stavu. |
| `cloud_storage` | `ansible/cloud-storage.yml`, `docker/cloud-storage/**`, `scripts/bootstrap-alpine-deploy.sh` a sdílené vstupy nasazení. |
| `monitoring` | `ansible/monitoring.yml`, `docker/monitoring/**` a sdílené vstupy nasazení. |
| `playground` | `ansible/playground.yml` a sdílené vstupy nasazení. |
| `dns` | `ansible/dns.yml`, `ansible/templates/**`, `docker/dns/**`, `scripts/bootstrap-alpine-deploy.sh` a sdílené vstupy nasazení. |

Sdílené vstupy nasazení jsou `ansible/inventory/**`, `config/**`,
`.github/actions/**`, `scripts/proxmox-known-hosts.sh`,
`scripts/wait-for-proxmox-guest-key.sh` a `scripts/deploy-workloads.sh`.
Workflow sloučí filtry hostitelů do výstupu `hosts`. Změna `terraform` nebo
`force_deploy` vybere všechny čtyři hostitele; jinak se vyberou jen odpovídající
hostitelé. Při přidání hostitele přidejte jeho vlastní filtr a zahrňte ho do
kroku `hosts`; viz
[Přidání VM nebo LXC](add-host.md#6-zapojení-hostitele-do-cd-workflow).

### 2. Terraform plán

Spouští se, když je `terraform` true nebo je zapnutý `force_deploy`.

1. `load-secrets` dešifruje `config/secrets.enc.yaml`, exportuje R2 a Proxmox
   přihlašovací údaje, zapíše SSH klíče a spustí `ssh-agent`.
2. `connect-proxmox` se připojí k Tailscale s tagem `tag:proxmox-ci`, nainstaluje
   připnutý host klíč a ověří SSH přístup.
3. V `terraform/` se spustí `terraform init -backend-config=backend.hcl` a
   `terraform plan -out=tfplan`.
4. Plán se zašifruje přes `sops --input-type binary` pro příjemce age v
   `.sops.yaml`. Nešifrovaný plán se smaže.
5. `terraform/tfplan.enc` se nahraje jako artefakt `terraform-plan` s retencí
   jeden den.

### 3. Terraform apply

Spouští se po úspěšném plánu. Stáhne artefakt, dešifruje ho pomocí
`SOPS_AGE_KEY`, inicializuje stejný backend a spustí
`terraform apply -auto-approve tfplan`. Nikdy neplánuje znovu, takže se aplikuje
zkontrolovaný plán. Job používá prostředí `prod`.

### 4. Nasazení workloadů pomocí Ansible

Deploy job se spustí, když:

- apply job uspěl, nebo byl Terraform přeskočen, protože se nezměnilo nic
  relevantního; a
- `hosts` není prázdné.

Z `config/infra.yaml` zjistí adresy hostitelů a poté spustí
[`scripts/deploy-workloads.sh`](../../scripts/deploy-workloads.sh) pro vybrané
hostitele paralelně. Každý hostitel spustí vlastní sekvenci:

- Cloud Storage VM: `scripts/bootstrap-alpine-deploy.sh`, `wait_for_connection`
  a `ansible/cloud-storage.yml`.
- Monitoring LXC: `scripts/wait-for-proxmox-guest-key.sh`,
  `wait_for_connection` a `ansible/monitoring.yml`.
- Playground VM: stejná sekvence a `ansible/playground.yml`.
- DNS VM: bootstrap, kontrola připojení a `ansible/dns.yml`.

Každý hostitel zapisuje do vlastního logu; skript vypíše všechny logy a pokud
některý hostitel selhal, krok selže až po dokončení ostatních.

Všechny příkazy Ansible používají Proxmox hostitele jako SSH jump host:

```bash
--ssh-common-args="-o ProxyJump=${PROXMOX_DEPLOY_USER}@${PROXMOX_HOST}"
```

Bootstrap skript vytvoří účet pro nasazení na Alpine VM z výchozího uživatele
obrazu. Debian guesti už mají použitelný cloud-init účet (`root` pro LXC,
`debian` pro playground VM).

## Složené akce

| Akce | Účel |
| --- | --- |
| `.github/actions/load-secrets` | Nainstaluje `yq` a `sops`, dešifruje soubor tajných hodnot, zamaskuje hodnoty, exportuje proměnné prostředí, zapíše SSH klíče a spustí `ssh-agent`. |
| `.github/actions/connect-proxmox` | Připojí Tailscale, nainstaluje připnutý host klíč a ověří přihlášení pro nasazení přes SSH. |
| `.github/actions/setup-ansible` | Nainstaluje připnuté verze Pythonu, Ansible, `ansible-lint`, `passlib` a `bcrypt` s pip cache. |

## Tajné hodnoty v pipeline

| Fáze | Jak čte přihlašovací údaje |
| --- | --- |
| Terraform | Data source `carlpett/sops` plus proměnné prostředí exportované z `load-secrets` (`PROXMOX_VE_API_TOKEN`, `AWS_ACCESS_KEY_ID`, `AWS_SECRET_ACCESS_KEY`). |
| Ansible | Lookup `community.sops.sops` v každém playbooku. |
| DNS stack | Ansible vyrenderuje `.env` s právy `0600` na VM s Cloudflare tokenem a ACME e-mailem. |

Žádný přihlašovací údaj se nekopíruje do souboru workflow. Kompletní seznam
tajných hodnot viz [Konfigurace](configuration.md#github-tajné-hodnoty-a-proměnné).

## Ruční nasazení

1. Otevřete **Actions → CD - Deploy to Proxmox → Run workflow**.
2. Vyberte větev (pro každodenní práci obvykle `dev`).
3. Zapněte `force_deploy`, pokud chcete spustit každou fázi.
4. Spusťte běh.

Push do `main` spustí CI a nasazení se spustí automaticky po úspěšném dokončení
tohoto CI běhu. Push do `dev` nenasazuje; použijte ruční spuštění z `dev`.

## Související

- [Terraform](terraform.md) pro prostředky, které se plánují.
- [Ansible](ansible.md) pro playbooky, které se spouštějí.
- [Provoz](operations.md) pro state a tajné hodnoty.
- [Odstraňování problémů](troubleshooting.md) pro neúspěšné běhy.
