# Terraform

**Jazyk / Language:** [English](../en/terraform.md) · Čeština

Terraform vlastní Proxmox vrstvu: stahuje cloudové obrazy, vytváří spravovanou
šablonu, klonuje VM a vytváří monitoring LXC. Načítá přímo commitovaný soubor
infrastruktury, takže workflow nemusí parsovat YAML.

## Soubory

| Soubor | Obsah |
| --- | --- |
| `terraform/main.tf` | Provider, SOPS data source, lokální hodnoty a všechny prostředky. |
| `terraform/variables.tf` | Velikost, název, bridge a ověření TLS Cloud Storage VM. |
| `terraform/outputs.tf` | Názvy hostitelů a adresy vytvořených guestů. |
| `terraform/backend.hcl` | Částečná konfigurace S3 backendu pro Cloudflare R2. |
| `terraform/templates/*.yaml` | Profily cloudových obrazů. |
| `terraform/.terraform.lock.hcl` | Lock soubor provideru. |

Provideři:

- [`bpg/proxmox`](https://registry.terraform.io/providers/bpg/proxmox/latest)
  `0.84.0` pro Proxmox prostředky.
- [`carlpett/sops`](https://registry.terraform.io/providers/carlpett/sops/latest)
  `1.3.0` pro dešifrování `config/secrets.enc.yaml`.

Vyžaduje se Terraform `>= 1.6.0`; CI připíná `1.13.3`.

## Tok konfigurace

```mermaid
flowchart LR
    Infra["config/infra.yaml"] -->|yamldecode| Locals
    Secrets["config/secrets.enc.yaml"] -->|sops_file| Locals
    Profile["terraform/templates/*.yaml"] -->|yamldecode| Locals
    Locals --> Resources
    Env["PROXMOX_VE_API_TOKEN<br/>AWS_ACCESS_KEY_ID / SECRET"] --> Provider
```

`local.cfg` je dekódovaný `config/infra.yaml`. `local.secrets` je dešifrovaný
SOPS data source. `local.template` je profil vybraný pomocí
`cloud_storage.template`.

Proxmox API token se nenačítá ze SOPS data source, protože konfigurace
provideru nemůže odkazovat na data source. Pochází z `PROXMOX_VE_API_TOKEN`,
který exportuje akce `load-secrets`. Formát je
`<token-id>=<token-secret>`.

## Prostředky

| Prostředek | Účel |
| --- | --- |
| `proxmox_virtual_environment_download_file.cloud_template_image` | Stáhne a ověří vybraný cloudový obraz na Proxmox nodu. |
| `proxmox_virtual_environment_vm.template` | Vytvoří znovupoužitelnou spravovanou šablonu z obrazu. |
| `proxmox_virtual_environment_hardware_mapping_dir.virtiofs` | Vytvoří adresářová mapování `immich` a `filebrowser` na Proxmox nodu, když je `cloud_storage.storage.virtiofs_shares` `true`. |
| `terraform_data.cloud_storage_rebootstrap` | Vynutí jedno nahrazení Cloud Storage VM, aby cloud-init proběhl znovu. |
| `proxmox_virtual_environment_vm.cloud_storage` | Naklonuje spravovanou šablonu a připojí virtiofs sdílené složky pro úložiště Immich/FileBrowser. |
| `proxmox_virtual_environment_vm.playground` | Naklonuje existující Debian šablonu podle `playground.template_vm_id`. |
| `proxmox_virtual_environment_vm.dns` | Naklonuje spravovanou Alpine šablonu pro AdGuard a Traefik. |
| `proxmox_virtual_environment_download_file.lxc_template` | Stáhne Debian 12 LXC šablonu. |
| `proxmox_virtual_environment_container.monitoring` | Vytvoří neprivilegovaný monitoring LXC. |

### Spravovaná šablona

`proxmox_virtual_environment_download_file` používá `content_type = "import"` a
ukládá obraz do `cloud_storage.image_datastore`. Šablona VM ho importuje jako
`raw` disk, což LVM-thin úložiště vyžaduje, a vytváří se s `template = true` a
`started = false`.

URL obrazu, název souboru, checksum, algoritmus checksumu, název šablony a VMID
šablony pocházejí pouze ze souboru profilu. Nic ve workflow je neduplikuje.

### Cloud Storage VM

VM klonuje spravovanou šablonu s `full = true`, získá statickou adresu z
`cloud_storage.network` a nastaví DNS na bránu plus `1.1.1.1`. Cloud-init
vytvoří `cloud_storage.bootstrap_user` s veřejným klíčem pro nasazení na VM a
heslem odvozeným ze soukromého klíče pro nasazení. Toto heslo existuje, aby účty
vytvořené cloud-init nezablokoval sshd s PAM; Ansible po převzetí vypne
ověřování heslem.

`terraform_data.cloud_storage_rebootstrap` je jednorázový spouštěč nahrazení.
Změna jeho hodnoty `input` znovu vytvoří Cloud Storage VM. Odstraňte ho nebo
změňte jen tehdy, když opravdu chcete rebuild.

Když je `cloud_storage.storage.virtiofs_shares` `true`, Terraform vytvoří
adresářová mapování `immich` a `filebrowser` na Proxmox nodu a přidá obě jako
zařízení `virtiofs` na VM. `./prepare-proxmox.sh` vytváří adresáře pod `/tank` a
přiděluje API uživateli oprávnění `Mapping`; Terraform je nevytváří.

### Playground VM

Playground VM nepoužívá spravovanou šablonu. Klonuje VMID v
`playground.template_vm_id`, který už musí na Proxmox nodu existovat. Znovu
používá datastore, podsíť, bránu a bridge Cloud Storage a nemá sdílené úložiště.

### DNS VM

DNS VM klonuje spravovanou Alpine šablonu. Pro sebe používá veřejné resolvery
(`1.1.1.1`, `9.9.9.9`), aby rozbitá konfigurace AdGuardu nemohla shodit DNS
samotné VM.

### Monitoring LXC

LXC je neprivilegovaný a má `features { nesting = true }`, což Docker v
neprivilegovaném kontejneru potřebuje. `keyctl` a `fuse` by pomohly, ale Proxmox
tyto příznaky omezuje na `root@pam`; Docker funguje i jen s `nesting`. Kontejner
se spouští při bootu a jeho účet root dostane klíč pro nasazení plus klíče
správců.

URL Debian LXC šablony je momentálně pevně zapsaná v `main.tf`. Pokud
potřebujete jinou distribuci nebo vydání, změňte ji tam; viz
[Přidání obrazu VM](add-image.md#lxc-šablony).

## Proměnné

| Proměnná | Výchozí | Používá ji |
| --- | --- | --- |
| `proxmox_tls_insecure` | `true` | Provider; přeskočí ověření TLS pro self-signed certifikát Proxmox API. |
| `vm_name` | `cloud-storage` | Název Cloud Storage VM. |
| `vm_cpu_cores` | `4` | CPU Cloud Storage VM. |
| `vm_memory_mb` | `8192` | Paměť Cloud Storage VM. |
| `vm_disk_gb` | `64` | Disk Cloud Storage VM. |
| `vm_network_bridge` | `vmbr0` | Bridge pro každou VM a LXC. |

Ostatní hostitelé mají velikosti v `config/infra.yaml`.

## Profily cloudových obrazů

Profil je malý YAML soubor:

```yaml
name: "alpine-324-cloud-template"
vm_id: 9001
image_url: "https://dl-cdn.alpinelinux.org/alpine/v3.24/releases/cloud/alpine-3.24.4-x86_64-cloudinit-r0.qcow2"
image_file_name: "alpine-324.qcow2"
image_checksum: "<raw hex checksum>"
image_checksum_algorithm: "sha512"
```

| Klíč | Význam |
| --- | --- |
| `name` | Název Proxmox šablony. |
| `vm_id` | VMID spravované šablony. Nesmí kolidovat s VM. |
| `image_url` | Přímá URL ke stažení. |
| `image_file_name` | Název souboru uloženého v Proxmox datastore. |
| `image_checksum` | Očekávaná hodnota checksumu. |
| `image_checksum_algorithm` | Algoritmus přijímaný providerem, například `sha512` nebo `sha256`. |

Profil používaný Cloud Storage VM a DNS VM se vybírá pomocí
`cloud_storage.template` v `config/infra.yaml`. Hodnota je název souboru bez
`.yaml`.

Terraform stáhne a ověří obraz na Proxmox nodu a pak vytvoří šablonu. Obraz
není uložen v Gitu. Celý postup najdete v
[Přidání obrazu VM](add-image.md).

## State

State je uložený v Cloudflare R2 bucketu přes S3 backend. Bucket, klíč, endpoint
a příznaky kompatibility se S3 jsou commitované v `terraform/backend.hcl`;
tajný je jen přístupový pár klíčů.

```bash
export AWS_ACCESS_KEY_ID=...
export AWS_SECRET_ACCESS_KEY=...
export PROXMOX_VE_API_TOKEN=...
export SOPS_AGE_KEY_FILE=~/.config/sops/age/keys.txt

terraform -chdir=terraform init -backend-config=backend.hcl
terraform -chdir=terraform state list
```

SOPS provider označí hodnoty jako citlivé ve výstupu CLI, ale dešifrované
hodnoty se přesto uloží do state. Bucket tedy obsahuje přihlašovací údaje z
`config/secrets.enc.yaml`; omezme přístup na identitu pro nasazení a správce.
Nikdy nezrcadlete state do tohoto veřejného repozitáře.

CD workflow plán před nahráním zašifruje a aplikuje přesně ten plán. Viz
[CI/CD](ci-cd.md#2-terraform-plán) a [Provoz](operations.md#terraform-state).

## Lokální příkazy

```bash
# Formatting and validation (no backend, no credentials)
terraform -chdir=terraform fmt -check -recursive
terraform -chdir=terraform init -backend=false
terraform -chdir=terraform validate

# Plan and apply with the real backend
terraform -chdir=terraform init -backend-config=backend.hcl
terraform -chdir=terraform plan -out=tfplan
terraform -chdir=terraform apply tfplan
```

`terraform plan` potřebuje SOPS age klíč a Proxmox API token. Lokální apply
obchází tok se šifrovaným plánem, který používá CD; pro důležité změny radši
použijte workflow.

## Výstupy

`terraform/outputs.tf` zpřístupňuje název a adresu každého guesta:
`cloud_storage_host_ip`, `cloud_storage_host_name`, `monitoring_host_ip`,
`monitoring_host_name`, `playground_host_ip`, `playground_host_name`,
`dns_host_ip` a `dns_host_name`.

## Související

- [Přidání VM nebo LXC](add-host.md) pro přidání prostředku.
- [Přidání obrazu VM](add-image.md) pro přidání nebo přepnutí profilu.
- [Ansible](ansible.md) pro konfigurační vrstvu.
- [Provoz](operations.md) pro state a obnovu.
