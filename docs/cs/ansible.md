# Ansible

**Jazyk / Language:** [English](../en/ansible.md) · Čeština

Ansible konfiguruje hosty poté, co je Terraform vytvoří. Vytváří uživatele,
instaluje balíčky, zpevňuje SSH, připravuje úložiště, renderuje konfiguraci,
kopíruje Compose stacky a slaďuje je pomocí Docker Compose v2.

## Inventory

[`ansible/inventory/proxmox.yml`](../../ansible/inventory/proxmox.yml) definuje
jednu skupinu pro každou roli hostitele. Adresy a uživatelé se v inventory
neduplikují: proměnná skupiny jednou načte `config/infra.yaml` a každý hostitel
na ni odkazuje.

```yaml
all:
  vars:
    infra: "{{ lookup('file', inventory_dir + '/../../config/infra.yaml') | from_yaml }}"
  children:
    cloud_storage_hosts:
      hosts:
        cloud_storage_vm:
          ansible_host: "{{ infra.cloud_storage.network.ip }}"
          ansible_user: "{{ infra.access.deploy_user }}"
    monitoring_hosts:
      hosts:
        monitoring_vm:
          ansible_host: "{{ infra.monitoring.ip }}"
          ansible_user: root
    playground_hosts:
      hosts:
        playground_vm:
          ansible_host: "{{ infra.playground.ip }}"
          ansible_user: debian
    dns_hosts:
      hosts:
        dns_vm:
          ansible_host: "{{ infra.dns.ip }}"
          ansible_user: "{{ infra.access.deploy_user }}"
```

| Skupina | Uživatel | Poznámky |
| --- | --- | --- |
| `cloud_storage_hosts` | `access.deploy_user` | Alpine VM; uživatele pro nasazení vytvoří bootstrap skript. |
| `monitoring_hosts` | `root` | Neprivilegovaný Debian LXC; Terraform nainstaluje klíč roota. |
| `playground_hosts` | `debian` | Debian cloud-init účet se sudo bez hesla. |
| `dns_hosts` | `access.deploy_user` | Alpine VM; stejný bootstrap postup jako cloud storage. |
| `proxmox_hosts` | `access.deploy_user` | Proxmox hostitel; slouží jako jump host, žádný playbook ho nekonfiguruje. |

Zobrazte přeložené inventory:

```bash
ansible-inventory -i ansible/inventory/proxmox.yml --graph
```

## Playbooky

| Playbook | Skupina | Co dělá |
| --- | --- | --- |
| [`cloud-storage.yml`](../../ansible/cloud-storage.yml) | `cloud_storage_hosts` | Čeká na cloud-init, zapíše DNS, nainstaluje základní balíčky a Docker, vytvoří `admin` a `deployer`, uzamkne uživatele image, připojí `/tank/immich` a `/tank/filebrowser` přes virtiofs, připraví vnořené adresáře a konfiguraci FileBrowseru, zpevní SSH, zkopíruje a spustí Cloud Storage stack. |
| [`dns.yml`](../../ansible/dns.yml) | `dns_hosts` | Stejné nastavení přístupu a Dockeru, vyrenderuje `AdGuardHome.yaml.j2` do `dns.data_path`, zapíše `.env` s právy `0600`, zkopíruje a spustí DNS stack. |
| [`monitoring.yml`](../../ansible/monitoring.yml) | `monitoring_hosts` | Nainstaluje Debian balíčky, Docker a Compose v2 plugin, zapíše `.env`, zkopíruje a spustí monitoring stack. |
| [`playground.yml`](../../ansible/playground.yml) | `playground_hosts` | Nainstaluje základní balíčky, Docker a Compose v2 plugin. Nenasazuje žádný stack. |

## Společný vzor

Každý playbook má stejný tvar:

1. `hosts` vybere inventory skupinu a `become: true` povolí eskalaci práv.
2. `vars_files` načte `config/infra.yaml`, takže playbook vidí stejné hodnoty jako
   Terraform.
3. Proměnná `secrets` dešifruje `config/secrets.enc.yaml` pomocí lookupu
   [`community.sops.sops`](https://docs.ansible.com/ansible/latest/collections/community/sops/)
   na controlleru. Hodnoty se nikdy nezapisují do repozitáře.
4. `pre_tasks` počkají na cloud-init, vypíšou jeho stav a ověří, že požadované
   konfigurační hodnoty jsou přítomné.
5. Úlohy pro přístup běží jako první, aby pozdější chyba nemohla uzamknout
   správce.
6. Balíčky a Docker se instalují balíčkovým manažerem distribuce.
7. Adresář stacku se zkopíruje pomocí `ansible.builtin.copy` a spustí pomocí
   [`community.docker.docker_compose_v2`](https://docs.ansible.com/ansible/latest/collections/community/docker/docker_compose_v2_module.html).
8. Handlery znovu načtou `sshd` nebo restartují AdGuard, když se změní jejich
   konfigurace.

Alpine playbooky instalují `docker` a `docker-cli-compose` pomocí `apk`. Debian
playbooky instalují `docker.io` pomocí `apt` a stahují Compose v2 CLI plugin do
`/usr/local/lib/docker/cli-plugins/docker-compose`, protože Debian bookworm nemá
balíček `docker-compose-v2`. Protože cloud-init při startu spouští `apk upgrade`,
Alpine playbooky restartují VM, pokud chybí moduly běžícího kernelu, aby Docker
nastartoval na aktualizovaném kernelu.

## Bootstrap na Alpine

Alpine cloudové obrazy ještě nemají účet pro nasazení. Terraform vloží veřejný
klíč pro nasazení do výchozího uživatele image
(`cloud_storage.bootstrap_user` / `dns.bootstrap_user`, obvykle `alpine`), který
má `doas` bez hesla. Před spuštěním Ansible
[`scripts/bootstrap-alpine-deploy.sh`](../../scripts/bootstrap-alpine-deploy.sh):

1. počká na SSH host klíč guesta přes Proxmox jump host;
2. počká na cloud-init;
3. nainstaluje `sudo`, vytvoří `access.deploy_user`, nainstaluje jeho klíč a
   udělí sudo bez hesla;
4. ověří, že uživatel pro nasazení může spustit `sudo -n true`.

Ansible poté zamkne uživatele `alpine` a odstraní jeho klíče, ale ponechá
bootstrap uživatele povoleného v `sshd`, aby při rotaci klíče pro nasazení
cloud-init mohl obnovit jeho klíč a bootstrap aktualizoval uživatele pro
nasazení. Bootstrap je idempotentní: pokud je uživatel pro nasazení už
použitelný, okamžitě skončí.

## Lokální spuštění Ansible

CD workflow spouští playbooky automaticky. Pro ruční spuštění potřebujete:

- přístup k Proxmox hostiteli po síti (obvykle Tailscale);
- soukromé klíče pro nasazení v `ssh-agent`;
- připnutý host klíč Proxmoxu v `~/.ssh/known_hosts`;
- `SOPS_AGE_KEY` nebo `SOPS_AGE_KEY_FILE` pro lookup tajných hodnot.

```bash
export SOPS_AGE_KEY_FILE=~/.config/sops/age/keys.txt
export PROXMOX_HOST=100.119.238.101
export PROXMOX_DEPLOY_USER=deployer

eval "$(ssh-agent -s)"
ssh-add ~/.ssh/proxmox_deploy ~/.ssh/cloud_storage_deploy

# Optional: install the pinned Proxmox host key (requires the fingerprint)
PROXMOX_HOST_KEY_FINGERPRINT=... \
  bash scripts/proxmox-known-hosts.sh "${PROXMOX_HOST}" ~/.ssh/known_hosts

ansible-inventory -i ansible/inventory/proxmox.yml --graph

ansible-playbook -i ansible/inventory/proxmox.yml \
  --limit cloud_storage_hosts \
  --ssh-common-args="-o ProxyJump=${PROXMOX_DEPLOY_USER}@${PROXMOX_HOST}" \
  ansible/cloud-storage.yml
```

Stejným vzorem použijte `dns_hosts`, `monitoring_hosts` nebo `playground_hosts`.
Pro Alpine guesta, který ještě nebyl bootstrappovaný, spusťte nejdřív bootstrap
skript:

```bash
CLOUD_STORAGE_DEPLOY_SSH_KEY_FILE=~/.ssh/cloud_storage_deploy \
  bash scripts/bootstrap-alpine-deploy.sh \
  <guest-ip> <gateway> "<label>" "${PROXMOX_DEPLOY_USER}" alpine
```

Skript také potřebuje `PROXMOX_HOST` a `PROXMOX_DEPLOY_USER`, aby přes jump host
zjistil host klíč guesta.

## Validace

```bash
ansible-lint ansible/
```

CI spouští stejný příkaz s připnutými verzemi z `.github/versions.env`. Balíček
Ansible community obsahuje kolekce `community.docker`, `community.sops`,
`ansible.posix` a `ansible.builtin`, které se zde používají.

## Přidání hostitele

Inventory skupinu, playbook a zapojení do nasazení najdete v
[Přidání VM nebo LXC](add-host.md#4-přidejte-ansible-inventory-skupinu-a-playbook).

## Související

- [Terraform](terraform.md) pro prostředky, které Ansible konfiguruje.
- [Docker](docker.md) pro stacky, které Ansible nasazuje.
- [CI/CD](ci-cd.md#4-nasazení-workloadů-pomocí-ansible) pro přesné pořadí, které
  používá pipeline.
- [Provoz](operations.md) pro klíče a přístup.
