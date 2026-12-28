# Provoz

**Jazyk / Language:** [English](../en/operations.md) · Čeština

Každodenní přístup, rotace přihlašovacích údajů, Terraform state, úložiště,
zálohy a obnova. Konkrétní chybové zprávy najdete v
[Odstraňování problémů](troubleshooting.md) a přehled hodnot v
[Konfiguraci](configuration.md).

## Model přístupu

SSH je jen na klíč a rozdělené podle rolí. Root je vyhrazený pro Proxmox konzoli.

| Účet | Kde | Přístup |
| --- | --- | --- |
| `root` | Proxmox hostitel a guesti | Jen konzole/noVNC. SSH přihlášení roota je vypnuté. |
| `access.admin_user` | Proxmox hostitel a každý guest | Lidský správce. Klíče z `config/ssh/admin/*.pub`, plné sudo (na Proxmox hostiteli bez hesla). |
| `access.deploy_user` | Proxmox hostitel | Automatizace. Jeden klíč z `proxmox_deploy_ssh_key`, bez sudo, povolené TCP forwarding pro jump host, bez TTY. |
| `access.deploy_user` | Alpine VM a monitoring LXC | Automatizace. Jeden klíč z `cloud_storage_deploy_ssh_key`, sudo bez hesla a skupina Docker. |
| `root` | Monitoring LXC | Automatizace root login s klíčem pro nasazení a klíči správců. |
| `debian` | Playground VM | Debian cloud-init účet se sudo bez hesla. |

Veřejné klíče správců jsou commitované, protože jsou veřejné. Soukromé klíče se
nikdy nedostanou do Gitu. Klíče pro nasazení na hostitele a na VM jsou oddělené,
takže rotace jednoho nikdy neuzamkne druhý.

### SSH příklady

```bash
# Administrator to the Proxmox host
ssh -i ~/.ssh/id_ed25519 admin@<proxmox-host>

# Administrator to a guest through the Proxmox jump host
ssh -J admin@<proxmox-host> admin@<guest-ip>

# Deployment user (automation)
ssh -i ~/.ssh/proxmox_deploy -J deployer@<proxmox-host> deployer@<guest-ip>

# Monitoring LXC
ssh -i ~/.ssh/proxmox_deploy -J deployer@<proxmox-host> root@<monitoring-ip>
```

Host klíč Proxmoxu je připnutý v `config/ssh/known_hosts`; jeho SHA256 fingerprint
je šifrovaný v `config/secrets.enc.yaml`. CI před připojením nainstaluje
připnutý záznam. Host klíče guestů jsou efemérní a zjišťují se přes ověřený
Proxmox jump host.

Po prvním nastavení spouštějte `./prepare-proxmox.sh` s `admin@<proxmox-host>`;
root SSH je záměrně vypnuté.

## Tajné hodnoty

Všechny přihlašovací údaje jsou v
[`config/secrets.enc.yaml`](../../config/secrets.enc.yaml), zašifrované age
příjemcem v `.sops.yaml`. Jediné GitHub tajemství je `SOPS_AGE_KEY`.

### Úprava tajné hodnoty

```bash
sops config/secrets.enc.yaml
git add config/secrets.enc.yaml
git commit -m "chore: rotate <secret>"
git push
```

SOPS dešifruje do vašeho editoru a při uložení znovu zašifruje. Nikdy nekopírujte
plaintext do workflow, commitu ani dokumentu.

### Záloha age klíče

Soukromý age klíč je obvykle v `~/.config/sops/age/keys.txt`. Pokud ho ztratíte,
všechny SOPS soubory musíte znovu zašifrovat novým klíčem. Zálohujte ho offline
a omezme k němu přístup. Setup skript může nahrát odpovídající klíč jako
`SOPS_AGE_KEY`; lokální kopii si nechte i po nahrání.

### Rotace klíčů a přihlašovacích údajů

| Přihlašovací údaj | Kroky |
| --- | --- |
| SSH klíče správce | Přidejte nový `.pub` do `config/ssh/admin/`. Spusťte `./prepare-proxmox.sh`, který ho nainstaluje na Proxmox hostitele, pak znovu spusťte Ansible playbooky na všech guestech. Ověřte nové přihlášení a odstraňte starý `.pub`. |
| Klíč pro nasazení na hostitele | Vygenerujte nový pár klíčů. Aktualizujte `proxmox_deploy_ssh_key` a `proxmox_deploy_ssh_public_key` v `config/secrets.enc.yaml`, commitněte a nasaďte. Pokud nepoužíváte setup skript, nejdřív autorizujte veřejný klíč na Proxmoxu. |
| Klíč pro nasazení na VM | Vygenerujte nový pár klíčů. Aktualizujte `cloud_storage_deploy_ssh_key` a `cloud_storage_deploy_ssh_public_key`. Terraform při dalším apply vloží veřejný klíč do Alpine obrazů (monitoring LXC se nahradí, protože se změnila jeho inicializace); bootstrap pomocí obnoveného klíče bootstrap uživatele aktualizuje účet pro nasazení a Ansible bootstrap uživatele znovu zamkne. |
| Proxmox API token | Vytvořte nový token nebo otočte tajnou hodnotu v Proxmoxu, aktualizujte `proxmox_api_token_id`/`proxmox_api_token_secret` a nasaďte. |
| Host klíč Proxmoxu | Po legitimní rotaci host klíče znovu spusťte `./prepare-proxmox.sh`; aktualizuje `config/ssh/known_hosts` a `proxmox_host_key_fingerprint`. Commitněte obojí. Nasazení selžou bezpečně, dokud si nebudou odpovídat. |
| Heslo roota VM | Nastavte `VM_ROOT_PASSWORD` v `report-proxmox-state.conf` a znovu spusťte `./prepare-proxmox.sh`, nebo ho zahešujte pomocí `openssl passwd -6` a aktualizujte `vm_root_password_hash` přes SOPS. Hash aplikují playbooky. |
| Tailscale OAuth klient | Otočte v Tailscale, aktualizujte `tailscale_oauth_client_id`/`tailscale_oauth_secret` a znovu nasaďte. |
| R2 state přihlašovací údaje | Otočte API token v Cloudflare, aktualizujte `terraform_s3_access_key_id`/`terraform_s3_secret_access_key` a znovu nasaďte. Starý klíč nechte, dokud plán neprojde. |
| Cloudflare DNS token | Otočte v Cloudflare, aktualizujte `cf_dns_api_token` a znovu nasaďte DNS stack. |
| Admin heslo AdGuardu | Změňte `adguard_admin_password` přes SOPS a znovu nasaďte. Playbook vyrenderuje nový bcrypt hash. |
| Admin heslo Grafanay | Playbook má výchozí `monitoring_grafana_admin_password` nastavené na `admin`. Nastavte ho pomocí `-e` pro lokální běh playbooku, nebo ho přidejte do souboru tajných hodnot a přečtěte v `ansible/monitoring.yml`, než Grafanu vystavíte. |

### Bezpečnostní poznámky

- Compose soubor Immich obsahuje pevné databázové přihlašovací údaje pro
  samostatný stack. Změňte je, pokud je hostitel vystavený mimo důvěryhodnou
  síť.
- Přihlašování Uptime Kuma je při provisioningu vypnuté, aby předvyplněné
  monitory fungovaly bez nastavování v prohlížeči. Port `3001` nechte interní
  nebo přidejte autentizaci.
- Výchozí admin heslo Grafanay je `admin`, dokud není nastavené
  `monitoring_grafana_admin_password`.
- `SOPS_AGE_KEY` je kořenem úložiště tajných hodnot. Chraňte ho řízením přístupu
  k repozitáři a offline zálohou.

## Terraform state

State je v soukromém Cloudflare R2 bucketu přes S3 backend nakonfigurovaný v
[`terraform/backend.hcl`](../../terraform/backend.hcl). Bucket, klíč state,
endpoint a příznaky kompatibility se S3 jsou commitované; tajný je jen přístupový
pár klíčů R2.

Plan i apply joby spouštějí `terraform init -backend-config=backend.hcl`. Plán se
zašifruje pomocí SOPS (`--input-type binary`) pro age příjemce v `.sops.yaml`,
nahraje jako artefakt s jedno denní retencí, dešifruje v apply jobu a aplikuje se
bez nového plánování. Plaintextový plán nikdy neopustí runner.

SOPS data source Terraformu označí hodnoty jako citlivé ve výstupu CLI, ale
dešifrované hodnoty se uloží do state. R2 bucket tedy obsahuje přihlašovací údaje
z `config/secrets.enc.yaml`. Omezte přístup k bucketu na identitu pro nasazení a
správce.

Nikdy nezrcadlete state do větve Gitu v tomto veřejném repozitáři. Pokud
potřebujete lokální kontrolu:

```bash
export AWS_ACCESS_KEY_ID=...
export AWS_SECRET_ACCESS_KEY=...
terraform -chdir=terraform init -backend-config=backend.hcl
terraform -chdir=terraform state list
```

### Obnova state

Pokud se state ztratí, cestou obnovy je politika verzování/lifecycle R2.
Zapněte verzování bucketu, pokud ještě není zapnuté. Pokud byl prostředek
odstraněn ze state, ale na Proxmoxu stále existuje, před apply ho importujte:

```bash
terraform -chdir=terraform import proxmox_virtual_environment_vm.cloud_storage <node>/<vm-id>
```

Přesné import ID prostředku najdete v dokumentaci provideru. Nikdy nemažte
bucket ani neodemykejte state během běžícího apply.

## ZFS pool

Setup skript vytváří pool jménem `tank` z `proxmox.zfs.drives` a
`proxmox.zfs.raid_level`:

- `raidz1`, `raidz2`, `mirror` nebo `none`.
- Disky jsou uvedené v potvrzovacím promptu a na hostiteli se zkontrolují, než se
  cokoli změní.
- Vytvoření poolu smaže uvedené disky; zvětšení smaže jen přidávané disky,
  stávající členy nechá nedotčené.
- Vytvoření je idempotentní: pokud `tank` existuje, skript přidá disky ze seznamu,
  které ještě nejsou členy poolu, pomocí `zpool add -f tank <device>`.
- Na serveru s jedním diskem, kde se Proxmox a data dělí o disk, nechte `drives`
  prázdné nebo odstraňte `zfs`.

Setup skript je jediné místo, které pool vytváří nebo zvětšuje. CI ZFS
nespravuje. Po úpravě seznamu disků znovu spusťte `./prepare-proxmox.sh` ze
stroje, který se dostane na hostitele.

Stejný skript vytváří `/tank/immich`, `/tank/filebrowser`,
`/tank/filebrowser/folder` a `/tank/filebrowser/data`, když je
`cloud_storage.storage.virtiofs_shares` `true`. Cloud Storage VM je připojuje
přes virtiofs, takže data aplikací jsou na ZFS poolu, ne na disku VM.

## Zálohy

V tomto repozitáři není implementovaná žádná zálohovací úloha. Rozhodněte a
zdokumentujte zálohovací politiku pro:

| Položka | Proč |
| --- | --- |
| Age soukromý klíč a `config/secrets.enc.yaml` | Bez nich nelze nasazení dešifrovat ani reprodukovat. |
| Bucket Terraform state | Eviduje každou VM, LXC a šablonu; ztráta vyžaduje import nebo rebuild. |
| `/tank/immich` | Knihovna a nahrávky Immich. |
| Docker volume `immich-postgres` | Databáze Immich. |
| `/tank/filebrowser/folder` a `/tank/filebrowser/data` | Soubory a konfigurace/databáze FileBrowseru. |
| Volume `traefik-acme` | ACME účet a certifikát; dají se vydat znovu, ale záloha ušetří limity. |
| `adguard-work` a `adguard/conf` | Data dotazů a konfigurace AdGuardu. |
| `grafana-data`, `prometheus-data`, `kuma-data` | Dashboardy, historie metrik a konfigurace monitorů. |

Docker volumes zálohujte pomocí `docker run --rm` a tar archivu, nebo použijte
funkci snapshotů úložiště. Než se na zálohu spolehnete, otestujte obnovu.

## Běžná nasazení

1. Vytvořte větev `feat/<short-name>` nebo `fix/<short-name>` z `dev`.
2. Proveďte změnu a spusťte validační příkazy v
   [Přispívání](contributing.md#lokální-validace).
3. Otevřete pull request proti `dev` nebo `main`.
4. Po review a mergi do `main` se CD spustí po úspěšném CI; můžete také spustit
   CD workflow s `force_deploy` z požadované větve.

Pipeline spouští Terraform plan, apply a Ansible deploy job. Jen cesty uvedené ve
filtrech změn spustí odpovídající fázi; viz [CI/CD](ci-cd.md).

### Vrácení změn

Revertujte commit na nové větvi a nechte pipeline běžet. Terraform může zničit
prostředky odstraněné z konfigurace nebo nahradit VM, když se změní neměnný
argument. Před revertem změny, která upravuje VM nebo disk, zazálohujte data a
zkontrolujte plán.

## Související

- [Odstraňování problémů](troubleshooting.md)
- [Konfigurace](configuration.md)
- [Začínáme](getting-started.md)
- [CI/CD](ci-cd.md)
