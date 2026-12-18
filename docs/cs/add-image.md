# Přidání obrazu VM

**Jazyk / Language:** [English](../en/add-image.md) · Čeština

Cloudové obrazy nejsou uložené v Gitu. Terraform je stahuje na Proxmox nodu z
profilu, který eviduje URL, název souboru, checksum a VMID šablony. Tato stránka
vysvětluje, jak přidat profil, přepnout vybraný obraz a použít existující
šablonu.

## Spravované profily cloudových obrazů

Profily jsou v `terraform/templates/<name>.yaml`. Aktivní profil pro Cloud
Storage VM a DNS VM se vybírá pomocí `cloud_storage.template` v
`config/infra.yaml`.

### 1. Vytvoření profilu

Zkopírujte existující soubor a upravte všechny hodnoty:

```bash
cp terraform/templates/alpine-324.yaml terraform/templates/ubuntu-2404.yaml
```

```yaml
# Cloud image profile used by the managed Cloud Storage template.
# Selected with cloud_storage.template in config/infra.yaml (file name without
# the .yaml suffix); read by Terraform with yamldecode().
name: "ubuntu-2404-cloud-template"
vm_id: 9002
image_url: "https://cloud-images.ubuntu.com/noble/current/noble-server-cloudimg-amd64.img"
image_file_name: "ubuntu-2404.qcow2"
image_checksum: "<sha256 hex digest>"
image_checksum_algorithm: "sha256"
```

| Pole | Povinné | Poznámky |
| --- | --- | --- |
| `name` | ano | Název Proxmox šablony. |
| `vm_id` | ano | VMID šablony; nesmí kolidovat s existující VM nebo LXC. |
| `image_url` | ano | Přímá URL ke stažení cloudového obrazu. |
| `image_file_name` | ano | Název souboru uloženého v Proxmox datastore. Zachovejte příponu diskového image odpovídající formátu, například `.qcow2`. |
| `image_checksum` | ano | Raw hex hodnota checksumu bez prefixu algoritmu. |
| `image_checksum_algorithm` | ano | Algoritmus přijímaný providerem, například `sha256` nebo `sha512`. |

Checksum získáte od poskytovatele image, nebo ho spočítejte:

```bash
curl --fail --location --output /tmp/image.qcow2 "<image_url>"
sha256sum /tmp/image.qcow2
```

Použijte checksum od upstream poskytovatele, když je zveřejněný; stažený obraz
necommitujte.

Profil vybírá URL obrazu a checksum. CPU šablony (2 jádra) a paměť (2048 MiB)
jsou pevně nastavené v [`terraform/main.tf`](../../terraform/main.tf); pokud
potřebujete jiné výchozí hodnoty šablony, upravte prostředek šablony.

### 2. Výběr profilu

```yaml
# config/infra.yaml
cloud_storage:
  template: "ubuntu-2404"
```

Hodnota je název souboru profilu bez `.yaml`. Ověřte konfiguraci proti schématu:

```bash
check-jsonschema --schemafile config/infra.schema.json config/infra.yaml
```

### 3. Naplánujte a nasaďte

```bash
terraform -chdir=terraform fmt -check -recursive
terraform -chdir=terraform init -backend=false
terraform -chdir=terraform validate
```

Commitněte profil a konfiguraci. Pushněte do `main` nebo ručně spusťte
**CD - Deploy to Proxmox** se zapnutým `force_deploy`. Terraform stáhne a ověří
obraz, vytvoří šablonu VM a naplánuje změny VM.

> **Před apply zkontrolujte plán.** Změna `cloud_storage.template` může nahradit
> spravovanou šablonu a v závislosti na vstupech klonu i Cloud Storage VM. Nejdřív
> zazálohujte data v `/tank` a Compose volumes, pak zkontrolujte plán v jobu
> **1. Terraform Plan**. Nepovažujte přepnutí šablony za in-place upgrade
> obrazu.

### Požadavky na obraz

- Obraz musí podporovat cloud-init a musí jít importovat jako disk (qcow2 nebo
  raw).
- LVM-thin datastore vyžadují raw importovaný disk; Terraform nastaví disk
  šablony na `file_format = "raw"`.
- Výchozí uživatel image musí umět vytvořit účet pro nasazení. Pro Alpine profily
  je to `alpine` s `doas` bez hesla; pro jiný obraz nastavte
  `cloud_storage.bootstrap_user` na odpovídajícího uživatele.
- `cloud_storage.image_datastore` musí být úložiště, které povoluje obsah
  `import`. Setup skript v případě potřeby povolí `import` na nakonfigurovaném
  image datastore.

## Existující šablony (bez stahování)

VM `playground` klonuje existující Proxmox šablonu podle VMID a spravovaný profil
nikdy nepoužívá. Použijte to, když už šablonu na nodu máte nebo si ji chcete
vytvořit ručně.

1. Stáhněte a importujte obraz na Proxmox hostiteli:

   ```bash
   wget -O /var/lib/vz/template/iso/debian-12.qcow2 \
     https://cloud.debian.org/images/cloud/bookworm/latest/debian-12-genericcloud-amd64.qcow2
   qm create 9000 --name debian-12-cloud-template --memory 2048 --cores 2 \
     --net0 virtio,bridge=vmbr0
   qm importdisk 9000 /var/lib/vz/template/iso/debian-12.qcow2 local-lvm
   qm set 9000 --scsihw virtio-scsi-pci --scsi0 local-lvm:vm-9000-disk-0
   qm set 9000 --ide2 local-lvm:cloudinit --boot c --bootdisk scsi0 \
     --serial0 socket --vga serial0
   qm template 9000
   ```

   Upravte VMID, bridge a názvy úložišť podle svého hostitele. Šablona musí
   obsahovat cloud-init disk.

2. Nastavte VMID v `config/infra.yaml`:

   ```yaml
   playground:
     template_vm_id: 9000
   ```

3. Aplikujte Terraformem. Terraform šablonu naklonuje, nastaví klíč pro nasazení
   a cloud-init účet (`debian`) a nakonfiguruje statickou adresu.

Playbook pro playground očekává Debian cloud-init uživatele `debian` se sudo bez
hesla. Pokud použijete jiný obraz, aktualizujte `ansible_user` v
`ansible/inventory/proxmox.yml` a předpoklady playbooku.

## LXC šablony

Monitoring kontejner stahuje Debian 12 LXC šablonu pomocí
`proxmox_virtual_environment_download_file.lxc_template` v
[`terraform/main.tf`](../../terraform/main.tf). Jeho URL a název souboru zatím
nejsou v `config/infra.yaml`. Pro jiný LXC obraz upravte `url` a `file_name` tam
a ponechte `content_type = "vztmpl"` a
`datastore_id = local.cfg.cloud_storage.image_datastore`.

LXC šablony jsou tarbally distribucí, ne cloudové obrazy. Nepoužívají profil
`terraform/templates/*.yaml`.

## Související

- [Terraform](terraform.md#profily-cloudových-obrazů) pro načítání profilů.
- [Konfigurace](configuration.md#cloud_storage) pro hodnoty, které vybírají a
  ukládají obrazy.
- [Přidání VM nebo LXC](add-host.md) pro nové hostitele.
- [Provoz](operations.md#zálohy) před nahrazením VM.
