# Začínáme

**Jazyk / Language:** [English](../en/getting-started.md) · Čeština

Tato stránka provede prvním nasazením: připravíte Proxmox hostitele, vytvoříte
šifrované tajné hodnoty a necháte GitHub Actions vytvořit VM a nasadit služby.
Jak komponenty a vrstvy zapadají dohromady, popisuje
[Architektura](architecture.md).

> **Než začnete:** `./prepare-proxmox.sh` vytvoří ZFS pool z disků
> nakonfigurovaných v `config/infra.yaml`. Tyto disky budou smazány. Před
> potvrzením promptu zkontrolujte seznam.

## Předpoklady

### Účty a síť

- [Proxmox VE](https://www.proxmox.com/en/proxmox-virtual-environment/overview)
  hostitele dostupného přes SSH jako `root` pro první nastavení (heslem nebo
  existujícím klíčem). Další opakování používají přes SSH účet správce.
- Účet [Tailscale](https://tailscale.com/) s OAuth klientem, který umí vytvořit
  nody s tagem `tag:proxmox-ci`.
- GitHub repozitář s povolenými Actions.
- Účet [Cloudflare](https://www.cloudflare.com/) s:
  - R2 bucketem pro Terraform state (výchozí konfigurace očekává bucket
    `tfstate`);
  - R2 API tokenem s přístupem pro čtení a zápis objektů;
  - API tokenem pro DNS-01 certifikáty (viz [DNS](dns.md#1-cloudflare-api-token-pro-vaši-zónu)).
- Alespoň jedním veřejným SSH klíčem správce.

### Lokální nástroje

Nainstalujte nástroje, které používají kroky nastavení a validace:

| Nástroj | Použití | Odkaz |
| --- | --- | --- |
| `ssh`, `ssh-keygen` | Připojení k Proxmoxu a správa klíčů. | [OpenSSH](https://www.openssh.com/) |
| `openssl` | Hashování hesla roota na VM. | [OpenSSL](https://www.openssl.org/) |
| `sops` | Šifrování `config/secrets.enc.yaml`. | [SOPS](https://github.com/getsops/sops) |
| `age-keygen` | Vytvoření age klíče, který dešifruje tajné hodnoty. | [age](https://github.com/FiloSottile/age) |
| `gh` | Nahrání repozitářového tajemství `SOPS_AGE_KEY`. | [GitHub CLI](https://cli.github.com/) |
| `terraform` | Volitelná lokální validace a plán. | [Terraform](https://developer.hashicorp.com/terraform/install) |
| `ansible` | Volitelné lokální spuštění playbooků. | [Ansible](https://docs.ansible.com/ansible/latest/installation_guide/) |
| `shellcheck`, `ansible-lint`, `actionlint` | Volitelná lokální validace. | Viz [Přispívání](contributing.md). |

Připnuté verze, které používá CI, jsou v `.github/versions.env`.

## 1. Příprava repozitáře

1. Naklonujte nebo rozvětvěte repozitář a přepněte se na větev, ze které
   nasazujete. `main` spouští CD workflow; `dev` slouží k vývoji a ručním
   nasazením.
2. Vložte alespoň jeden veřejný SSH klíč správce do `config/ssh/admin/`:

   ```bash
   cp ~/.ssh/id_ed25519.pub config/ssh/admin/
   ```

   Podporuje se více souborů `*.pub`. Nainstalují se na Proxmox hostitele a na
   každou VM pro účet `access.admin_user`.

3. Zkontrolujte [`config/infra.yaml`](../../config/infra.yaml). Minimálně
   nastavte:
   - `proxmox.node` a `proxmox.host`;
   - `proxmox.zfs.drives` a `proxmox.zfs.raid_level`;
   - `cloud_storage.id`, `cloud_storage.network` a `cloud_storage.template`;
   - bloky `playground`, `monitoring` a `dns`.

   Úplný přehled polí je v [Konfiguraci](configuration.md).

## 2. Vyplnění přihlašovacích údajů pro nastavení

```bash
cp report-proxmox-state.conf.example report-proxmox-state.conf
```

Upravte `report-proxmox-state.conf` a vyplňte:

| Hodnota | Kde ji získat |
| --- | --- |
| `TS_OAUTH_CLIENT_ID`, `TS_OAUTH_SECRET` | Administrace Tailscale → **Settings → OAuth clients**. |
| `GITHUB_PROXMOX_DEPLOY_KEY_PATH`, `GITHUB_CLOUD_STORAGE_DEPLOY_KEY_PATH` | Cesty ke dvěma soukromým SSH klíčům, nebo `generate` pro vytvoření dočasných Ed25519 klíčů. |
| `TF_STATE_S3_KEY_ID`, `TF_STATE_S3_KEY_SECRET` | Cloudflare R2 API token. |
| `CF_DNS_API_TOKEN` | Cloudflare API token s oprávněním `Zone:DNS:Edit` pro vaši zónu. |
| `ADGUARD_ADMIN_PASSWORD` | Silné heslo pro administraci AdGuard Home. |

`report-proxmox-state.conf` je v `.gitignore`, protože obsahuje přihlašovací
údaje. Nikdy ho necommitujte. Pokud soubor chybí, skript nastavení za vás
zkopíruje ukázkový soubor.

Skript také čte `VM_ROOT_PASSWORD` z tohoto souboru, pokud je nastavená. Pokud
nastavená není, jednou se na ni zeptá a do šifrovaného souboru uloží pouze její
hash.

## 3. Spuštění nastavení hostitele

```bash
./prepare-proxmox.sh
```

Skript:

1. Vytvoří nebo ověří age klíč v `~/.config/sops/age/keys.txt` a zkontroluje,
   že odpovídá příjemci v `.sops.yaml`.
2. Vyzve vás ke kontrole `config/infra.yaml` a `report-proxmox-state.conf` a pak
   vypíše ZFS disky, které se použijí.
3. Připojí se k Proxmoxu jako `root` (nebo při opakování jako správce s
   bezheslovým sudo) a vytvoří:
   - účet správce s klíči z `config/ssh/admin/`;
   - účet pro nasazení bez sudo, používaný pouze jako SSH jump host;
   - Proxmox API token pro `access.deploy_api_user`;
   - ZFS pool `tank`, případně přidá nové disky do existujícího poolu;
   - adresáře pod `/tank` sdílené s Cloud Storage VM přes virtiofs;
   - volitelnou konfiguraci Wake-on-LAN a Tailscale.
4. Posbírá stav hostitele, připne SSH klíč Proxmox hostitele a zapíše
   `config/secrets.enc.yaml` s příjemcem age z `.sops.yaml`.
5. Nabídne nahrání soukromého age klíče jako GitHub tajemství `SOPS_AGE_KEY`.
6. Ověří přihlášení pro nasazení a pak na hostiteli vypne SSH pro roota a
   ověřování heslem. Správce dostane bezheslové sudo, aby další opakování mohlo
   použít `<admin>@<host>` bez root SSH.

Zálohujte age klíč. Bez něj je nutné znovu zašifrovat každý SOPS soubor.

## 4. Commit šifrovaných tajných hodnot

```bash
git add config/secrets.enc.yaml config/ssh/known_hosts
git commit -m "chore: update deployment secrets"
git push
```

`config/secrets.enc.yaml` lze bezpečně commitovat, protože je šifrovaný.
Nešifrovaný `report-proxmox-state.conf` zůstává lokálně. Pushněte do `main`,
nebo pushněte větev a workflow spusťte ručně.

## 5. Spuštění prvního nasazení

CD workflow se spustí automaticky po úspěšném CI běhu na `main`, nebo ručně přes
**Actions → CD - Deploy to Proxmox → Run workflow**. Vyberte větev a zapněte
`force_deploy`, aby se spustily všechny fáze i tehdy, když detekce změn nic
nenajde.

První běh:

1. Stáhne vybraný cloudový obraz a vytvoří spravovanou Proxmox šablonu.
2. Vytvoří VM `cloud-storage`, `playground` a `dns` a LXC `monitoring`.
3. Připraví účet pro nasazení na Alpine VM.
4. Spustí Ansible playbooky a nastartuje Compose stacky.

První běh může trvat 30–60 minut, protože stahuje obrazy a kontejnerové image.
Další běhy jsou inkrementální.

## 6. Ověření

### Služby

| Kontrola | Očekávaný výsledek |
| --- | --- |
| `http://<cloud-storage-ip>:2283` | Immich se spustí a zobrazí úvodní nastavení. |
| `http://<cloud-storage-ip>:8080` | Načte se FileBrowser Quantum. |
| `http://<dns-ip>:3000` | Administrace AdGuard Home. |
| `http://<monitoring-ip>:3000` | Přihlášení do Grafanay. |
| `http://<monitoring-ip>:3001` | Stavová stránka Uptime Kuma. |
| `http://<monitoring-ip>:9090` | Prometheus UI. |

### DNS a HTTPS

Poté, co klienta v LAN namiřujete na DNS VM (viz [DNS](dns.md#3-dns-v-lan-namiřte-klienty-na-adguard)):

```bash
nslookup immich.home.rehacek.dev 10.10.10.33
curl -v https://immich.home.rehacek.dev
curl -v https://grafana.home.rehacek.dev
curl -v https://uptime.home.rehacek.dev
```

Názvy hostitelů závisí na `dns.domain` a routerech v
`docker/dns/traefik/dynamic.yml`. Nahraďte `home.rehacek.dev` vaší doménou.

### Workflow

**CI - Validate** i **CD - Deploy to Proxmox** by měly být v záložce Actions
zelené. Pokud některá fáze selže, viz [Odstraňování problémů](troubleshooting.md).

## Další kroky

- Před změnou adres, velikostí nebo tajných hodnot si přečtěte
  [Konfiguraci](configuration.md).
- Pro SSH přístup, rotaci klíčů a obnovu si přečtěte [Provoz](operations.md).
- Pro rozšíření stacku použijte [Přidání VM nebo LXC](add-host.md).
