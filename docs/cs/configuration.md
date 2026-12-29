# Konfigurace

**Jazyk / Language:** [English](../en/configuration.md) · Čeština

Všechny netajné hodnoty infrastruktury jsou v jednom commitovaném souboru,
[`config/infra.yaml`](../../config/infra.yaml). Přihlašovací údaje jsou v
SOPS-šifrovaném [`config/secrets.enc.yaml`](../../config/secrets.enc.yaml).
Tato stránka je přehledem polí pro oba soubory a vysvětluje, co upravit;
nepopisuje, jak Terraform nebo Ansible tyto hodnoty používají.

## `config/infra.yaml`

Soubor je v CI validován proti
[`config/infra.schema.json`](../../config/infra.schema.json), takže chybějící
povinný klíč nebo špatný typ selže v pull requestu ještě před nasazením.

Lokální validace:

```bash
python -m pip install check-jsonschema
check-jsonschema --schemafile config/infra.schema.json config/infra.yaml
```

### `access`

| Klíč | Typ | Účel |
| --- | --- | --- |
| `admin_user` | string | Lidský účet správce na Proxmox hostiteli a na každém guestu. Má sudo a klíče z `admin_authorized_keys_dir`. |
| `admin_authorized_keys_dir` | string | Adresář s jedním nebo více `*.pub` veřejnými klíči správce. Výchozí `config/ssh/admin`. |
| `deploy_user` | string | Automatizační účet. Na Proxmox hostiteli nemá sudo a slouží jako SSH jump host. Na VM má sudo bez hesla a skupinu Docker. |
| `deploy_api_user` | string | Uživatel Proxmox API (bez `@pve`) používaný skriptem nastavení a Terraformem. Nesmí to být `root`. |

Účet správce a účet pro nasazení musí být různé.

### `proxmox`

| Klíč | Typ | Účel |
| --- | --- | --- |
| `node` | string | Název Proxmox nodu, jak je vidět v Proxmox UI (název nodu `pve`). |
| `host` | string | Adresa používaná Terraformem a jako Ansible jump host. Obvykle to je Tailscale adresa nodu, aby k němu CI mělo přístup bez vystavení API. |
| `zfs.raid_level` | enum | `raidz1`, `raidz2`, `mirror` nebo `none`. `none` vytvoří jednozařízový pool bez redundance. |
| `zfs.drives` | list | Celá bloková zařízení jako `/dev/sdc`. Skript nastavení je při vytvoření poolu smaže; opakování přidá a smaže jen disky, které ještě nejsou v poolu. Prázdný seznam data pool přeskočí. |

`zfs` je volitelné. Na serveru s jedním diskem, kde se Proxmox a data dělí o
jeden disk, `zfs` odstraňte nebo nastavte `drives: []`.

### `cloud_storage`

| Klíč | Typ | Účel |
| --- | --- | --- |
| `template` | string | Název profilu cloudového obrazu z `terraform/templates/` bez `.yaml`. Výchozí `alpine-324`. |
| `bootstrap_user` | string | Výchozí uživatel obrazu s `doas` bez hesla. Používá se pro vytvoření a rotaci účtu pro nasazení; Ansible ho po každém bootstrapu zamkne a odstraní jeho klíče. U Alpine je to `alpine`. |
| `id` | integer | Proxmox VM ID. |
| `datastore` | string | Datastore pro disky VM. |
| `image_datastore` | string | Datastore pro stažené cloudové obrazy a LXC šablony. Musí povolovat obsah `import`. |
| `network.ip` | IPv4 | Statická adresa VM. |
| `network.cidr` | integer | Prefix podsítě, například `24`. |
| `network.gateway` | IPv4 | Výchozí brána; zároveň první DNS resolver. |
| `deploy.path` | path | Adresář na VM, kam se zkopíruje Compose stack. |
| `storage.virtiofs_shares` | boolean | Připojí `/tank/immich` a `/tank/filebrowser` z adresářů na Proxmox ZFS poolu přes virtiofs. V `config/infra.yaml` je nastavené na `true`; `false` použijte jen pro ponechání na disku VM. |

CPU, paměť, velikost disku a síťový bridge Cloud Storage VM jsou proměnné
Terraformu, ne klíče v `infra.yaml`. Jejich výchozí hodnoty jsou v
[`terraform/variables.tf`](../../terraform/variables.tf):

| Proměnná | Výchozí | Účel |
| --- | --- | --- |
| `vm_name` | `cloud-storage` | Název VM. |
| `vm_cpu_cores` | `4` | Počet CPU jader. |
| `vm_memory_mb` | `8192` | Paměť v MiB. |
| `vm_disk_gb` | `64` | Velikost disku v GiB. |
| `vm_network_bridge` | `vmbr0` | Proxmox bridge pro všechny VM a LXC. |
| `proxmox_tls_insecure` | `true` | Přeskočí ověření TLS pro Proxmox API. |

Výchozí hodnotu změňte v `terraform/variables.tf`, nebo ji pro jeden plán
přepište pomocí `-var`. Ostatní hostitelé mají velikosti v `infra.yaml`.

### `playground`

Dočasná Debian VM klonovaná ze šablony, která už na Proxmoxu existuje.

| Klíč | Typ | Účel |
| --- | --- | --- |
| `id` | integer | Proxmox VM ID. |
| `name` | string | Název VM. |
| `template_vm_id` | integer | VMID existující Debian cloud šablony. Výchozí `9000`. |
| `ip` | IPv4 | Statická adresa. |
| `cpu_cores` | integer | Počet CPU jader. |
| `memory_mb` | integer | Paměť v MiB. |
| `disk_gb` | integer | Velikost disku v GiB. |

Používá `cloud_storage.datastore`, `cloud_storage.network.cidr`,
`cloud_storage.network.gateway` a `vm_network_bridge`. Nemá připojené sdílené
úložiště.

### `monitoring`

Neprivilegovaný Debian LXC s Grafanou, Prometheem a Uptime Kuma.

| Klíč | Typ | Účel |
| --- | --- | --- |
| `id` | integer | ID kontejneru. |
| `name` | string | Hostname a název kontejneru. |
| `datastore` | string | Datastore pro disk kontejneru. |
| `ip` | IPv4 | Statická adresa. |
| `cpu_cores` | integer | Počet CPU jader. |
| `memory_mb` | integer | Paměť v MiB. |
| `disk_gb` | integer | Velikost disku v GiB. |
| `deploy.path` | path | Adresář, kam se zkopíruje Compose stack. |

Používá síť, bránu, CIDR, bridge a `image_datastore` Cloud Storage VM.

### `dns`

Alpine VM s AdGuard Home a Traefikem.

| Klíč | Typ | Účel |
| --- | --- | --- |
| `id` | integer | Proxmox VM ID. |
| `name` | string | Název VM. |
| `datastore` | string | Datastore pro disk VM. |
| `bootstrap_user` | string | Výchozí uživatel obrazu s `doas` bez hesla. Používá se pro vytvoření a rotaci účtu pro nasazení; Ansible ho po každém bootstrapu zamkne a odstraní jeho klíče. |
| `ip` | IPv4 | Statická adresa; zároveň adresa, kterou klienti v LAN používají jako DNS a adresa Traefik ingressu. |
| `cpu_cores` | integer | Počet CPU jader. |
| `memory_mb` | integer | Paměť v MiB. |
| `disk_gb` | integer | Velikost disku v GiB. |
| `deploy.path` | path | Adresář, kam se zkopíruje Compose stack. |
| `data_path` | path | Konfigurace a data AdGuardu mimo deploy path, aby je kopírování stacku nemohlo smazat. |
| `domain` | string | Lokální split-horizon doména, například `home.example.com`. |
| `acme_email` | email | E-mail účtu Let's Encrypt pro Traefik. |

DNS VM používá `cloud_storage.network.cidr`, `cloud_storage.network.gateway`,
`cloud_storage.datastore` a `vm_network_bridge`.

## `config/secrets.enc.yaml`

Každý přihlašovací údaj je v tomto SOPS souboru, zašifrovaný příjemcem age v
[`.sops.yaml`](../../.sops.yaml). Jediné GitHub tajemství je `SOPS_AGE_KEY`,
soukromý klíč, který soubor dešifruje.

| Hodnota | Použití |
| --- | --- |
| `proxmox_api_token_id`, `proxmox_api_token_secret` | Proxmox API token používaný Terraformem. |
| `proxmox_deploy_ssh_key`, `proxmox_deploy_ssh_public_key` | Klíč pro nasazení na Proxmox hostitele. |
| `proxmox_host_key_fingerprint` | Připnutý SHA256 fingerprint SSH klíče Proxmox hostitele. |
| `cloud_storage_deploy_ssh_key`, `cloud_storage_deploy_ssh_public_key` | Klíč pro nasazení vložený do Alpine VM a používaný Ansiblem. |
| `vm_root_password_hash` | Hash hesla roota pro konzoli každé VM a LXC. |
| `tailscale_oauth_client_id`, `tailscale_oauth_secret` | OAuth klient používaný CI runnery. |
| `terraform_s3_access_key_id`, `terraform_s3_secret_access_key` | Cloudflare R2 přihlašovací údaje pro Terraform state backend. |
| `cf_dns_api_token` | Cloudflare DNS-01 token pro Traefik. |
| `adguard_admin_password` | Heslo správce AdGuard Home; Ansible vyrenderuje bcrypt hash. |

Úprava tajné hodnoty:

```bash
sops config/secrets.enc.yaml
git add config/secrets.enc.yaml
git commit -m "chore: rotate deployment secret"
```

SOPS soubor dešifruje do vašeho editoru a při uložení ho znovu zašifruje.
Nedešifrujte soubor do pracovního stromu a nikdy necommitujte
`report-proxmox-state.conf`.

### GitHub tajné hodnoty a proměnné

| Název | Druh | Účel |
| --- | --- | --- |
| `SOPS_AGE_KEY` | tajemství | Soukromý age klíč, který dešifruje `config/secrets.enc.yaml`. |

Žádné další repozitářové tajemství není potřeba. Hodnoty, které dřív žily v
GitHub proměnných, nyní pocházejí z `config/infra.yaml` a zbytek dešifruje z
SOPS souboru akce `load-secrets`.

### `report-proxmox-state.conf`

Tento lokální soubor v `.gitignore` používají pouze `./prepare-proxmox.sh` a
`scripts/report-proxmox-state.sh` k sestavení šifrovaného souboru tajných
hodnot.

| Hodnota | Účel |
| --- | --- |
| `TS_OAUTH_CLIENT_ID`, `TS_OAUTH_SECRET` | Tailscale OAuth klient. |
| `GITHUB_PROXMOX_DEPLOY_KEY_PATH` | Cesta k soukromému klíči pro nasazení na hostitele, nebo `generate`. |
| `GITHUB_CLOUD_STORAGE_DEPLOY_KEY_PATH` | Cesta k soukromému klíči pro nasazení na VM, nebo `generate`. |
| `TF_STATE_S3_KEY_ID`, `TF_STATE_S3_KEY_SECRET` | Přístupový pár klíčů R2. |
| `CF_DNS_API_TOKEN` | Cloudflare DNS-01 token. |
| `ADGUARD_ADMIN_PASSWORD` | Heslo správce AdGuardu. |
| `VM_ROOT_PASSWORD` | Volitelné; heslo roota pro konzoli VM. Když není nastavené, skript se na něj zeptá. |

Začněte souborem [`report-proxmox-state.conf.example`](../../report-proxmox-state.conf.example).

## Kde co změnit

| Změna | Soubor |
| --- | --- |
| Adresa, ID, velikost, datastore VM nebo LXC | `config/infra.yaml` |
| CPU, paměť, disk, bridge Cloud Storage VM | `terraform/variables.tf` |
| URL cloudového obrazu, checksum, VMID šablony | `terraform/templates/<name>.yaml` |
| Vybraný cloudový obraz | `config/infra.yaml` → `cloud_storage.template` |
| Proxmox node, host, ZFS pool | `config/infra.yaml` |
| Klíče správce | `config/ssh/admin/*.pub` |
| Jakýkoli přihlašovací údaj | `config/secrets.enc.yaml` přes `sops` |
| Bucket nebo endpoint Terraform state | `terraform/backend.hcl` |
| Služby Compose, porty, volumes | `docker/<stack>/compose.yml` |
| Traefik routery a backendy | `docker/dns/traefik/dynamic.yml` |
| AdGuard rewrites a filtry | `ansible/templates/AdGuardHome.yaml.j2` |
| Balíčky nebo kroky Ansible | `ansible/<host>.yml` |
| Pořadí nasazení nebo detekce změn | `.github/workflows/deploy.yml` |

## Související

- [Začínáme](getting-started.md) pro první běh.
- [Přidání VM nebo LXC](add-host.md), když přidáváte nový blok do `infra.yaml`.
- [Přidání obrazu VM](add-image.md) pro profily šablon.
- [Provoz](operations.md) pro rotaci tajných hodnot a state.
