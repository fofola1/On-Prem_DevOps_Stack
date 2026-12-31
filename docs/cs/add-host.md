# Přidání VM nebo LXC

**Jazyk / Language:** [English](../en/add-host.md) · Čeština

Tento návod přidá nového hostitele od začátku do konce: konfiguraci, JSON Schema,
Terraform, Ansible, Docker a CD workflow. Používá fiktivní Alpine VM jménem
`media` na `10.10.10.41` a upozorňuje na rozdíly pro Debian LXC.

Než začnete, zvolte ID hostitele (nesmí kolidovat s existující VM nebo LXC),
nepoužitou statickou adresu v podsíti `cloud_storage` a základní image:

- **Spravovaná Alpine VM:** naklonujte `proxmox_virtual_environment_vm.template`
  (stejnou šablonu jako `cloud-storage` a `dns`).
- **Existující šablona:** klonujte podle VMID, jako `playground`.
- **Nový cloudový obraz:** nejdřív vytvořte profil podle
  [Přidání obrazu VM](add-image.md).
- **LXC:** použijte Debian LXC šablonu, kterou už Terraform stahuje.

## Soubory k úpravě

| Soubor | Změna |
| --- | --- |
| `config/infra.yaml` | Přidejte blok hostitele. |
| `config/infra.schema.json` | Přidejte blok do `required` a definujte jeho vlastnosti. |
| `terraform/main.tf` | Přidejte lokální hodnoty a prostředek. |
| `terraform/outputs.tf` | Volitelně vystavte název a adresu. |
| `ansible/inventory/proxmox.yml` | Přidejte skupinu hostitele. |
| `ansible/<host>.yml` | Přidejte playbook. |
| `docker/<stack>/compose.yml` | Přidejte Compose stack (pokud hostitel provozuje služby). |
| `.github/workflows/deploy.yml` | Přidejte výstupy adres, proměnné prostředí, bootstrap a spuštění playbooku. |
| `docs/en/*` a `docs/cs/*` | Zdokumentujte hostitele a odkažte na něj z indexu. |

## 1. Přidejte hostitele do `config/infra.yaml`

Přidejte blok na nejvyšší úrovni:

```yaml
# Media VM. Cloned from the managed Alpine template.
media:
  id: 124
  name: "media"
  datastore: "local-lvm"
  bootstrap_user: "alpine"
  # Reuse cloud_storage networking: same subnet, gateway, and CIDR.
  ip: "10.10.10.41"
  cpu_cores: 2
  memory_mb: 2048
  disk_gb: 16
  deploy:
    path: "/opt/media"
```

Název bloku (`media`) se stane klíčem v Terraformu (`local.cfg.media`) a v
Ansible (`media.*` v playbooku).

Pro Debian LXC vynechejte `bootstrap_user` (Terraform nainstaluje klíč roota
přímo):

```yaml
notes:
  id: 125
  name: "notes"
  datastore: "local-lvm"
  ip: "10.10.10.42"
  cpu_cores: 1
  memory_mb: 1024
  disk_gb: 8
  deploy:
    path: "/opt/notes"
```

## 2. Rozšiřte `config/infra.schema.json`

`additionalProperties` je `false` pro kořenový objekt i každý blok, takže CI
nový klíč odmítne, dokud se schéma neaktualizuje.

Přidejte název bloku do kořenového seznamu `required`:

```json
"required": ["access", "proxmox", "cloud_storage", "playground", "monitoring", "dns", "media"]
```

Pak přidejte `media` do `properties`:

```json
"media": {
  "type": "object",
  "additionalProperties": false,
  "required": ["id", "name", "datastore", "bootstrap_user", "ip", "cpu_cores", "memory_mb", "disk_gb", "deploy"],
  "properties": {
    "id": { "$ref": "#/$defs/vmId" },
    "name": { "type": "string", "minLength": 1 },
    "datastore": { "type": "string", "minLength": 1 },
    "bootstrap_user": { "type": "string", "minLength": 1 },
    "ip": { "type": "string", "format": "ipv4" },
    "cpu_cores": { "type": "integer", "minimum": 1 },
    "memory_mb": { "type": "integer", "minimum": 512 },
    "disk_gb": { "type": "integer", "minimum": 1 },
    "deploy": { "$ref": "#/$defs/deployPath" }
  }
}
```

Pokud používáte `cpu_cores`, `memory_mb` a `disk_gb` jako v ukázce, zahrňte
jejich definice vlastností výše. Ověřte:

```bash
check-jsonschema --schemafile config/infra.schema.json config/infra.yaml
```

## 3. Přidejte Terraform prostředek

Přidejte lokální hodnoty do `terraform/main.tf`:

```hcl
media_id             = local.cfg.media.id
media_name           = local.cfg.media.name
media_datastore      = local.cfg.media.datastore
media_ipv4           = local.cfg.media.ip
media_cpu            = local.cfg.media.cpu_cores
media_memory         = local.cfg.media.memory_mb
media_disk_gb        = local.cfg.media.disk_gb
media_bootstrap_user = local.cfg.media.bootstrap_user
```

### VM naklonovaná ze spravované Alpine šablony

```hcl
resource "proxmox_virtual_environment_vm" "media" {
  name      = local.media_name
  node_name = local.proxmox_node
  vm_id     = local.media_id
  started   = true

  clone {
    datastore_id = local.media_datastore
    vm_id        = proxmox_virtual_environment_vm.template.vm_id
    full         = true
  }

  cpu {
    cores = local.media_cpu
  }

  memory {
    dedicated = local.media_memory
  }

  disk {
    datastore_id = local.media_datastore
    interface    = "scsi0"
    size         = local.media_disk_gb
  }

  network_device {
    bridge = var.vm_network_bridge
  }

  initialization {
    datastore_id = local.media_datastore

    dns {
      servers = [local.vm_ipv4_gateway, "1.1.1.1"]
    }

    ip_config {
      ipv4 {
        address = "${local.media_ipv4}/${local.vm_ipv4_cidr}"
        gateway = local.vm_ipv4_gateway
      }
    }

    # The image user has passwordless doas; bootstrap uses it once.
    user_account {
      username = local.media_bootstrap_user
      keys     = [local.vm_deploy_ssh_public_key]
      password = local.vm_deploy_password
    }
  }
}
```

`local.vm_ipv4_gateway` a `local.vm_ipv4_cidr` pocházejí z bloku
`cloud_storage.network`, stejně jako u stávajících VM. Pokud hostitel nemá
sdílet datastore Cloud Storage, použijte místo toho
`local.dns_ipv4`/`local.dns_datastore`.

### LXC používající Debian šablonu

```hcl
resource "proxmox_virtual_environment_container" "notes" {
  node_name     = local.proxmox_node
  vm_id         = local.notes_id
  unprivileged  = true
  started       = true
  start_on_boot = true

  features {
    nesting = true
  }

  operating_system {
    template_file_id = proxmox_virtual_environment_download_file.lxc_template.id
    type             = "debian"
  }

  cpu {
    cores = local.notes_cpu
  }

  memory {
    dedicated = local.notes_memory
    swap      = 0
  }

  disk {
    datastore_id = local.notes_datastore
    size         = local.notes_disk_gb
  }

  network_interface {
    name   = "eth0"
    bridge = var.vm_network_bridge
  }

  initialization {
    hostname = local.notes_name

    dns {
      servers = [local.vm_ipv4_gateway, "1.1.1.1"]
    }

    ip_config {
      ipv4 {
        address = "${local.notes_ipv4}/${local.vm_ipv4_cidr}"
        gateway = local.vm_ipv4_gateway
      }
    }

    user_account {
      keys = concat([local.vm_deploy_ssh_public_key], local.admin_authorized_keys)
    }
  }
}
```

Stávající `lxc_template` je standardní Debian 12 tarball. Pokud potřebujete jinou
distribuci, změňte jeho URL v `terraform/main.tf`, jak je popsáno v
[Přidání obrazu VM](add-image.md#lxc-šablony). Přidejte odpovídající lokální
hodnoty pro `notes_*` do stejného bloku `locals`.

### Výstup a validace

Přidejte výstup do `terraform/outputs.tf`:

```hcl
output "media_host_ip" {
  value = local.media_ipv4
}

output "media_host_name" {
  value = local.media_name
}
```

Ověřte:

```bash
terraform -chdir=terraform fmt -recursive
terraform -chdir=terraform init -backend=false
terraform -chdir=terraform validate
```

## 4. Přidejte Ansible inventory skupinu a playbook

Přidejte skupinu do [`ansible/inventory/proxmox.yml`](../../ansible/inventory/proxmox.yml):

```yaml
    media_hosts:
      hosts:
        media_vm:
          ansible_host: "{{ infra.media.ip }}"
          ansible_user: "{{ infra.access.deploy_user }}"
```

Pro Debian LXC použijte `ansible_user: root`, stejně jako `monitoring_hosts`.

Vytvořte `ansible/media.yml`. Pro Alpine VM zkopírujte úlohy pro přístup, DNS,
balíčky, Docker a zpevnění SSH z
[`ansible/cloud-storage.yml`](../../ansible/cloud-storage.yml). Tyto úlohy
nastaví heslo roota pro konzoli, vytvoří `admin` s commitovanými klíči, zamknou
`alpine`, udělí `deployer` sudo a přístup k Dockeru a zpevní `sshd`. Minimální
playbook, který jen instaluje Docker, by tyto úlohy nechal neudělané.

Výchozí bod s úlohami pro Docker a nasazení:

```yaml
---
- name: Configure the Media VM
  hosts: media_hosts
  become: true
  gather_facts: true

  vars_files:
    - ../config/infra.yaml

  vars:
    secrets: "{{ lookup('community.sops.sops', playbook_dir ~ '/../config/secrets.enc.yaml') | from_yaml }}"

  pre_tasks:
    - name: Wait up to five minutes for cloud-init
      ansible.builtin.command:
        cmd: timeout 300 cloud-init status --wait
      changed_when: false
      failed_when: false

    - name: Verify the deployment settings are configured
      ansible.builtin.assert:
        that:
          - media.deploy.path | length > 0
          - cloud_storage.network.gateway | length > 0

  tasks:
    - name: Configure DNS resolvers
      ansible.builtin.copy:
        dest: /etc/resolv.conf
        mode: "0644"
        content: |
          nameserver {{ cloud_storage.network.gateway }}
          nameserver 1.1.1.1

    - name: Install base packages
      ansible.builtin.package:
        name:
          - ca-certificates
          - curl
          - python3
          - rsync
          - sudo
        state: present

    - name: Install Docker Engine and Compose
      ansible.builtin.package:
        name:
          - docker
          - docker-cli-compose
        state: present
        update_cache: true

    - name: Enable the Docker service
      ansible.builtin.service:
        name: docker
        state: started
        enabled: true

    - name: Create the deployment directory
      ansible.builtin.file:
        path: "{{ media.deploy.path }}"
        state: directory
        owner: "{{ access.deploy_user }}"
        group: "{{ access.deploy_user }}"
        mode: "0755"

    - name: Copy the Compose stack
      ansible.builtin.copy:
        src: ../docker/media/
        dest: "{{ media.deploy.path }}/"
        owner: "{{ access.deploy_user }}"
        group: "{{ access.deploy_user }}"
        mode: preserve

    - name: Deploy the Media stack
      community.docker.docker_compose_v2:
        project_src: "{{ media.deploy.path }}"
        state: present
        pull: always
        remove_orphans: true
        wait: true
        wait_timeout: 300
```

Pro Debian hostitele nahraďte Alpine úlohy pro balíčky vzorem pro Debian z
[`ansible/monitoring.yml`](../../ansible/monitoring.yml): `ansible.builtin.apt`
pro `docker.io`, úlohu `get_url` pro Compose plugin a předpoklady o
`ansible_user`. Nekopírujte Alpine názvy balíčků `apk` na Debian.

Pokud stack potřebuje `.env`, přidejte úlohu `ansible.builtin.copy` s právy
`0600` a hodnotami z `secrets`, jako to dělá `ansible/dns.yml`. Nikdy
nezapisujte tajné hodnoty do repozitáře.

Přidejte handler pro reload `sshd`, pokud vaše zkopírované úlohy pro přístup
nějaký notifikují.

## 5. Přidejte Docker stack

Vytvořte `docker/media/compose.yml`:

```yaml
services:
  app:
    image: example/app:stable
    container_name: media-app
    restart: unless-stopped
    ports:
      - "8096:8096"
    volumes:
      - media-data:/data

volumes:
  media-data:
```

Playbook zkopíruje celý adresář `docker/media/` do `media.deploy.path`, takže
tam nechte Compose soubor i případnou konfiguraci služby. Další bind mounty
definujte jako adresáře, které playbook nejdřív vytvoří. Podrobnosti o stacku a
validaci najdete v [Dockeru](docker.md).

## 6. Zapojení hostitele do CD workflow

Upravte [`.github/workflows/deploy.yml`](../../.github/workflows/deploy.yml) a
[`scripts/deploy-workloads.sh`](../../scripts/deploy-workloads.sh):

1. **Vyřešte adresu** v kroku `Resolve guest settings`. Přidejte nové klíče do
   slovníku `values`:

   ```python
   "media_host_ip": config["media"]["ip"],
   "media_bootstrap_user": config["media"]["bootstrap_user"],
   ```

   Workflow selže, pokud je některá hodnota v tomto slovníku prázdná.

2. **Exportujte proměnné** v bloku `env` kroku
   `Run Ansible and Compose deployments`:

   ```yaml
   MEDIA_HOST_IP: ${{ steps.infra.outputs.media_host_ip }}
   MEDIA_BOOTSTRAP_USER: ${{ steps.infra.outputs.media_bootstrap_user }}
   ```

3. **Přidejte deploy funkci** do `scripts/deploy-workloads.sh`. Rozšiřte usage
   zprávu a case v `run_workload` o `media` a přidejte funkci vedle stávajících
   hostitelů. Pro Alpine VM:

   ```bash
   deploy_media() {
   	require_env MEDIA_HOST_IP MEDIA_BOOTSTRAP_USER \
   		CLOUD_STORAGE_GATEWAY CLOUD_STORAGE_DEPLOY_SSH_KEY_FILE
   	test -f ansible/media.yml
   	bash scripts/bootstrap-alpine-deploy.sh \
   		"${MEDIA_HOST_IP}" "${CLOUD_STORAGE_GATEWAY}" \
   		"Media VM" "${PROXMOX_DEPLOY_USER}" "${MEDIA_BOOTSTRAP_USER}"
   	ansible media_hosts -i ansible/inventory/proxmox.yml \
   		-m wait_for_connection -a 'timeout=300' "${ansible_common_args[@]}"
   	ansible-playbook -i ansible/inventory/proxmox.yml --limit media_hosts \
   		"${ansible_common_args[@]}" ansible/media.yml
   }
   ```

   Pro Debian LXC nebo existující šablonu přeskočte Alpine bootstrap a použijte
   čekání na host klíč guesta, jako to dělá `deploy_monitoring`:

   ```bash
   deploy_media() {
   	require_env MEDIA_HOST_IP
   	test -f ansible/media.yml
   	bash scripts/wait-for-proxmox-guest-key.sh \
   		"${MEDIA_HOST_IP}" "Media LXC" 300
   	ansible media_hosts -i ansible/inventory/proxmox.yml \
   		-m wait_for_connection -a 'timeout=300' "${ansible_common_args[@]}"
   	ansible-playbook -i ansible/inventory/proxmox.yml --limit media_hosts \
   		"${ansible_common_args[@]}" ansible/media.yml
   }
   ```

   Všechny vybrané workloady běží paralelně, takže nový playbook nesmí záviset
   na tom, že se jiný workload nakonfiguruje během stejného běhu.

4. **Zkontrolujte detekci změn.** Přidejte do `detect-changes` filtr `media`
   s cestami specifickými pro hostitele a sdílenými vstupy nasazení, například:

   ```yaml
   media:
       - 'ansible/media.yml'
       - 'ansible/inventory/**'
       - 'config/**'
       - '.github/actions/**'
       - 'scripts/wait-for-proxmox-guest-key.sh'
       - 'scripts/proxmox-known-hosts.sh'
       - 'scripts/deploy-workloads.sh'
       - 'docker/media/**'
   ```

   Pokud hostitel používá Alpine bootstrap, přidejte i jeho skript. Dále přidejte
   `MEDIA: ${{ steps.filter.outputs.media }}` do bloku `env` kroku
   `Resolve deploy workloads` a zahrňte `media` do pole `hosts` v obou větvích
   tohoto kroku. Stávající sdílené filtry (`config/**`, `ansible/inventory/**` a
   `.github/actions/**`) už spouštějí všechny hostitele; `terraform` a
   `force_deploy` vybírají všechny čtyři stávající hostitele, takže tam přidejte
   i `media`.

5. **Kontroly souborů.** Deploy funkce před spuštěním zkontroluje existenci
   `ansible/media.yml` pomocí `test -f` a `require_env` ověří proměnné, které
   používá.

## 7. Dokumentace a validace

Pokud hostitel provozuje uživatelské služby, přidejte stránku komponenty pod
`docs/en/` a její český překlad pod `docs/cs/`. Odkažte na ni z
[`docs/en/README.md`](README.md) a [`docs/cs/README.md`](../cs/README.md) a z
tabulky služeb v kořenovém [`README.md`](../../README.md). Aktualizujte
[Konfiguraci](configuration.md) o nová pole v `config/infra.yaml`.

Spusťte lokální validační sadu:

```bash
terraform -chdir=terraform fmt -check -recursive
terraform -chdir=terraform init -backend=false && terraform -chdir=terraform validate
check-jsonschema --schemafile config/infra.schema.json config/infra.yaml
ansible-lint ansible/
docker compose -f docker/media/compose.yml config --quiet
bash scripts/validate-layout.sh
shellcheck scripts/*.sh prepare-proxmox.sh prepare-proxmox-remote.sh
```

Commitněte na větvi `feat/<name>`, otevřete pull request a po mergi pushněte do
`main` nebo ručně spusťte **CD - Deploy to Proxmox** s `force_deploy`.

## 8. Ověření

1. Zkontrolujte job **1. Terraform Plan**: nová VM nebo LXC by se měla vytvořit
   před apply.
2. Zkontrolujte logy deploy jobu pro bootstrap, `wait_for_connection` a běh
   `ansible-playbook`; každý vybraný hostitel vypíše vlastní sekci logu.
3. Ověřte SSH:

   ```bash
   ssh -J deployer@<proxmox-host> deployer@10.10.10.41
   ```

   Pro LXC použijte `root@10.10.10.42`; pro playground `debian@...`.

4. Na guestu:

   ```bash
   docker version
   docker compose version
   cd /opt/media
   docker compose ps
   ```

5. Služby s UI otevřete na portu nebo je nasměrujte přes Traefik a DNS. Přidejte
   router do `docker/dns/traefik/dynamic.yml` a rewrite do
   `ansible/templates/AdGuardHome.yaml.j2`; viz [DNS](dns.md).

## Běžné problémy

| Příznak | Příčina |
| --- | --- |
| CI selže na schema | Nový blok chybí v `config/infra.schema.json` nebo nesouhlasí typ vlastnosti. |
| Terraform selže na adrese | Adresa je mimo CIDR `cloud_storage.network` nebo je VMID už použitý. |
| Bootstrap vyprší | `bootstrap_user` neodpovídá výchozímu uživateli image nebo VM nemá trasu/DNS k balíčkovému mirroru. |
| Ansible se nemůže připojit | Host klíč guesta nebyl naskenovaný přes jump host nebo klíč pro nasazení není v `ssh-agent` pro lokální běh. |
| SSH funguje, ale sudo selže | Bootstrap na Alpine VM neproběhl; znovu spusťte `scripts/bootstrap-alpine-deploy.sh`. |
| Stack se po pushi nenasadil | Detekce změn nezachytila upravené cesty nebo workflow neběželo s `force_deploy`. |

## Související

- [Přidání obrazu VM](add-image.md)
- [Konfigurace](configuration.md)
- [Terraform](terraform.md)
- [Ansible](ansible.md)
- [Docker](docker.md)
- [CI/CD](ci-cd.md)
