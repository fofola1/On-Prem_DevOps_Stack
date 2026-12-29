# Odstraňování problémů

**Jazyk / Language:** [English](../en/troubleshooting.md) · Čeština

Kam se podívat, když validační job nebo nasazení selže. Příkazy předpokládají, že
znáte adresy hostitelů z `config/infra.yaml`.

## Chyby workflow

| Příznak | Kontrola | Oprava |
| --- | --- | --- |
| CI selže na `config/infra.yaml` | `check-jsonschema --schemafile config/infra.schema.json config/infra.yaml` | Opravte hodnotu nebo aktualizujte schéma; viz [Přidání VM nebo LXC](add-host.md#2-rozšiřte-configinfraschemajson). |
| Validace Terraformu selže | `terraform -chdir=terraform fmt -check -recursive` a `validate` | Spusťte `terraform fmt -recursive`; opravte chyby provideru nebo lookupu. |
| `SOPS_AGE_KEY is not set` | Repozitářové tajemství `SOPS_AGE_KEY` | Přidejte repozitářové tajemství; viz [Začínáme](getting-started.md#2-vyplnění-přihlašovacích-údajů-pro-nastavení). |
| `config/secrets.enc.yaml is missing` | Soubor je commitovaný ve větvi | Commitněte šifrovaný soubor ze setupu. |
| Fáze se po pushi nespustila | Filtry detekce změn | Zkontrolujte výstup `detect-changes` a [CI/CD](ci-cd.md#1-detekce-změn). Spusťte ručně s `force_deploy`. |
| Připojení Tailscale selže | OAuth klient umí tag `tag:proxmox-ci`; `proxmox.host` je dostupný v tailnetu | Opravte OAuth klienta nebo adresu hostitele. |
| Terraform state lock | Předchozí apply byl přerušen | Počkejte, než lock zmizí; `terraform force-unlock` použijte až po potvrzení, že neběží žádný apply. |

## SSH a host klíče

| Příznak | Příčina | Oprava |
| --- | --- | --- |
| `Host key verification failed` nebo nesouhlas fingerprintu | `config/ssh/known_hosts` neodpovídá šifrovanému fingerprintu | Po legitimní rotaci klíče znovu spusťte `./prepare-proxmox.sh` a commitněte `config/ssh/known_hosts` i šifrovaný fingerprint. |
| Nelze se připojit SSH k Proxmox hostiteli | Root SSH je záměrně vypnuté | Přihlaste se jako `access.admin_user` s commitovaným klíčem. Při opakování `./prepare-proxmox.sh` použijte `admin@<host>`; pokud ještě není nastavené bezheslové sudo, použijte Proxmox konzoli s heslem roota. |
| Nelze se připojit SSH k VM | Klíč pro nasazení není v `ssh-agent`, špatný uživatel nebo chybí host klíč guesta | Použijte `ssh -vvv -J deployer@<proxmox-host> deployer@<guest-ip>`; přidejte klíč pro nasazení do `ssh-agent`. |
| Bootstrap uživatel selže | Výchozí uživatel image se liší od `bootstrap_user` nebo chybí `doas` bez hesla | Ověřte profil image; zkontrolujte `cloud_storage.bootstrap_user` / `dns.bootstrap_user`. |
| `Permission denied (publickey)` pro `deployer` | Bootstrap neproběhl nebo byl klíč otočen bez aktualizace hostitele | Znovu spusťte `scripts/bootstrap-alpine-deploy.sh` přes CD workflow nebo lokálně. |

Celý model přístupu najdete v [Provozu](operations.md#model-přístupu).

## Cloud-init a balíčky

Pipeline čeká na cloud-init, ale ohlásí jeho stav, místo aby okamžitě selhala.
Ansible před úlohami pro balíčky vypíše `cloud-init status --long`.

| Příznak | Příčina | Oprava |
| --- | --- | --- |
| Cloud-init hlásí `status: error` | Statická síť nemá DNS nebo trasu k bráně | Zkontrolujte výstup Ansible jobu; ověřte `cloud_storage.network.gateway` v `config/infra.yaml`. |
| `Failed to update the package cache` nebo časový limit `apk` | VM se nedostane k bráně nebo uvedeným resolverům | Zkontrolujte `ip route` a `/etc/resolv.conf`; Ansible přepíše resolvery na bránu plus `1.1.1.1`. Opravte bránu v `config/infra.yaml`. |
| Docker selže s `Failed to initialize nft: Protocol not supported` nebo chybí moduly kernelu | Cloud-init aktualizoval balíček kernelu, ale VM stále běží na starém kernelu | Znovu spusťte playbook; detekuje chybějící `/lib/modules/<běžící-kernel>` a VM restartuje. |
| Bootstrap `apk add sudo` selže po opakováních | Během bootstrapu není DNS/egress | Opravte bránu/DNS; znovu spusťte workflow. |
| `Permission check failed (..., SDN.Use)` | Chybí SDN ACL ze setupu | Znovu spusťte `./prepare-proxmox.sh` ze stroje, který se dostane na hostitele. |
| `Permission check failed (..., Mapping.Use)` | Chybí oprávnění pro adresářová mapování ze setupu | Znovu spusťte `./prepare-proxmox.sh`, který aktualizuje roli API a ACL `/mapping/dir`. |

## Terraform a Proxmox

| Příznak | Příčina | Oprava |
| --- | --- | --- |
| `VM already exists` | Guest s nakonfigurovaným VMID existuje mimo state | Importujte ho do state nebo zvolte jiné ID. |
| Vytvoření `ZFS pool` selhalo | Chybí disk nebo je špatné zařízení v `proxmox.zfs.drives` | Opravte seznam v `config/infra.yaml` a znovu spusťte `./prepare-proxmox.sh`; data na těchto discích se smažou. |
| Úložiště nemůže `import` cloudový obraz | Typy obsahu `image_datastore` nemají `import` | Znovu spusťte setup skript; v případě potřeby povolí `import`. |
| Nesouhlas `image checksum` | Špatný checksum/algoritmus nebo změněný upstream obraz | Aktualizujte profil zveřejněným checksumem; viz [Přidání obrazu VM](add-image.md). |
| Kolize VMID šablony | `vm_id` profilu je už použitý | Zvolte nepoužitý VMID v `terraform/templates/<name>.yaml`. |
| Plán chce nahradit VM | Změnil se neměnný atribut (šablona, disk, vstupy klonu) | Zkontrolujte plán; nejdřív zazálohujte. Viz [Přidání obrazu VM](add-image.md#3-naplánujte-a-nasaďte). |
| Terraform se nepřihlásí k Proxmoxu | `proxmox_api_token_id`/`secret` nebo oprávnění tokenu | Otočte nebo znovu vytvořte token; ověřte, že je exportovaný `PROXMOX_VE_API_TOKEN`. |
| Inicializace R2 backendu selže | Špatné R2 klíče nebo bucket/oprávnění | Ověřte klíče `terraform_s3_*` a bucket `tfstate` v `terraform/backend.hcl`. |

## Ansible

| Příznak | Příčina | Oprava |
| --- | --- | --- |
| `ansible` nemůže dešifrovat tajné hodnoty | `SOPS_AGE_KEY` není nastavený pro lokální běh | Exportujte `SOPS_AGE_KEY_FILE` nebo `SOPS_AGE_KEY`. |
| `THE TASK INCLUDED A FILE WITH SECRETS` / `no_log` | Očekávané u úloh s tajnými hodnotami | Výstup úlohy kontrolujte jen v případě potřeby; hodnoty jsou maskované. |
| `sshd -t` selže | Chyba syntaxe v `/etc/ssh/sshd_config.d/10-onprem.conf` | Otevřete soubor na guestu; playbook ho validuje před reloadem. |
| `docker compose` nenalezeno | Chybí Compose plugin na Debianu | Ověřte, že `/usr/local/lib/docker/cli-plugins/docker-compose` je spustitelný, nebo znovu spusťte playbook. |
| Playbook se nemůže připojit k LXC | Host klíč guesta ještě nebyl naskenovaný | `scripts/wait-for-proxmox-guest-key.sh` skenuje přes jump host; zkontrolujte, že běžel před `wait_for_connection`. |

## Docker služby

| Příznak | Kde zkontrolovat | Oprava |
| --- | --- | --- |
| Kontejner se neustále restartuje | `cd <deploy path> && docker compose ps` a `logs <service>` | Opravte konfiguraci, tajné hodnoty nebo oprávnění a znovu spusťte playbook/workflow. |
| Migrace databáze Immich selže | `docker compose logs immich-database immich` | Ověřte, že je databáze zdravá a volume je zapisovatelný. |
| FileBrowser nemůže zapisovat | Vlastnictví `/tank/filebrowser/folder` a `/tank/filebrowser/data` | Nastavte vlastnictví `1000:1000`; znovu spusťte Cloud Storage playbook. |
| Immich/FileBrowser ukazuje jen ~60 GB volného místa | `/tank` je stále na 64 GiB disku VM, protože je `virtiofs_shares` `false` nebo nejsou sdílené složky připojené | Nastavte `cloud_storage.storage.virtiofs_shares: true`, znovu spusťte `./prepare-proxmox.sh`, aplikujte Terraform a nasaďte přes Ansible. |
| Chybí sdílené složky virtiofs | `mount | grep virtiofs` na VM | Znovu spusťte `./prepare-proxmox.sh`, který vytvoří adresáře pod `/tank` a oprávnění Mapping, ponechte `cloud_storage.storage.virtiofs_shares: true` a znovu nasaďte. |
| `docker compose config` selže v CI | Syntaxe Compose nebo chybějící proměnná | Spusťte `docker compose -f docker/<stack>/compose.yml config` lokálně. |
| Chybí `.env` DNS stacku | Soubor s právy `0600` v `dns.deploy.path` | Znovu spusťte `ansible/dns.yml`; vyrenderuje soubor ze SOPS. |
| Monitoring stack se nespustí | Příznaky LXC | Potvrďte `nesting = true` na kontejneru v Proxmoxu. |

## DNS a TLS

| Příznak | Příčina | Oprava |
| --- | --- | --- |
| Chyby `acme` v Traefiku | `cf_dns_api_token` chybí, je neplatný nebo nemá `Zone:DNS:Edit` / `Zone:Zone:Read` | Otočte token, aktualizujte SOPS a znovu nasaďte; viz [DNS](dns.md#1-cloudflare-api-token-pro-vaši-zónu). |
| `NXDOMAIN` pro lokální názvy | Klient nepoužívá DNS VM nebo chybí rewrite v AdGuardu | Namiřte DHCP DNS na DNS VM; ověřte `nslookup <name> <dns-ip>`. |
| Varování certifikátu v prohlížeči | Certifikát se ještě nevydal nebo špatná doména | Zkontrolujte `docker compose logs traefik`; ověřte, že doména odpovídá `dns.domain` v `config/infra.yaml` a statickým Traefik souborům. |
| UI AdGuardu je nedostupné | Mapování portu nebo pád kontejneru | Zkontrolujte `docker compose ps` a logy; otevřete `http://<dns-ip>:3000`. |
| AdGuard blokuje vlastní DNS VM | N/A | DNS VM používá pro sebe veřejné resolvery; neměňte `/etc/resolv.conf` na DNS VM na AdGuard. |
| Změna `dns.domain` rozbije směrování | Doména je statická v konfiguraci Traefiku a šabloně AdGuardu | Aktualizujte najednou `docker/dns/traefik/traefik.yml`, `dynamic.yml` a šablonu AdGuardu. |

## Monitoring

| Příznak | Kontrola | Oprava |
| --- | --- | --- |
| Grafana nemá data | Cíle Promethea na `http://<monitoring-ip>:9090/targets` | Ověřte, že cíl `uptime-kuma` je up, a datasource URL je `http://prometheus:9090`. |
| Uptime Kuma nemá monitory | `docker compose logs kuma-setup` v `/opt/monitoring` | Jednorázový kontejner musí úspěšně skončit; znovu spusťte monitoring playbook. |
| Přihlášení admina Grafanay selže | `GF_SECURITY_ADMIN_USER`/`PASSWORD` z `.env` | Uživatel je výchozí `admin`, heslo `admin`; nastavte `monitoring_grafana_admin_password` a znovu nasaďte. |
| Kuma žádá přihlášení | Nastavení `disableAuth` | Provisioning ho nastaví; zkontrolujte, že setup kontejner běžel nad stejným volume `kuma-data`. |

## Obnova

- **Uzamčený SSH:** použijte Proxmox konzoli/noVNC s heslem roota
  (z `vm_root_password_hash`) nebo klíč správce. Root SSH je záměrně vypnuté.
- **Neúspěšný apply:** opravte příčinu, commitněte a znovu spusťte workflow.
  Terraform aplikuje nový plán; starý artefakt plánu se znovu nepoužije.
- **Neúspěšný deploy po úspěšném apply:** znovu spusťte workflow s
  `force_deploy` nebo spusťte selhávající playbook. Guesti už existují.
- **Ztracená tajná hodnota:** obnovte age klíč, nebo vytvořte nový klíč a znovu
  zašifrujte `config/secrets.enc.yaml` novým příjemcem v `.sops.yaml`; poté
  aktualizujte `SOPS_AGE_KEY`.
- **Ztracený Terraform state:** obnovte verzi R2 bucketu nebo importujte
  existující guesty. Nevytvářejte duplicitní VM se stejnými VMID.

## Související

- [Provoz](operations.md)
- [Začínáme](getting-started.md)
- [Konfigurace](configuration.md)
- [DNS](dns.md)
- [Monitoring](monitoring.md)
- [Přidání VM nebo LXC](add-host.md)
