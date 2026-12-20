# DNS a ingress

**Jazyk / Language:** [English](../en/dns.md) · Čeština

VM `dns` provozuje [AdGuard Home](https://github.com/AdguardTeam/AdGuardHome) pro
split-horizon DNS a [Traefik](https://traefik.io/traefik/) pro lokální ukončení
TLS a směrování. Je provisionovaná Terraformem, konfigurovaná
[`ansible/dns.yml`](../../ansible/dns.yml) a provozuje stack v
[`docker/dns/`](../../docker/dns/).

## Architektura

```mermaid
flowchart LR
    LAN["LAN client"] -->|DNS :53| AG["AdGuard Home<br/>dns.ip"]
    AG -->|*.home.example.com| AG
    AG -->|everything else| PUB["1.1.1.1 / 9.9.9.9"]
    LAN -->|HTTPS :443| TR["Traefik<br/>dns.ip"]
    TR -->|immich.home.example.com| IMM["cloud-storage:2283"]
    TR -->|files.home.example.com| FB["cloud-storage:8080"]
    TR -->|adguard.home.example.com| AG
    TR -->|grafana.home.example.com| GRAF["monitoring:3000"]
    TR -->|uptime.home.example.com| KUMA["monitoring:3001"]
```

- **Split horizon:** lokální názvy se překládají na DNS VM (Traefik) a lokální
  provoz jde přímo tam. Neprochází přes Cloudflare DNS.
- **Jen lokální názvy:** `dns.domain` a `*.dns.domain` obsluhuje jen AdGuard.
  Pro lokální doménu nejsou potřeba žádné veřejné DNS záznamy.
- **TLS:** Traefik požádá [Let's Encrypt](https://letsencrypt.org/) o wildcard
  certifikát pro `dns.domain` a `*.dns.domain` pomocí výzvy **Cloudflare
  DNS-01**. Certifikát je uložen v Docker volume `traefik-acme`.
- **AdGuard:** běží na DNS `:53` a admin UI na `:3000`. Jeho konfiguraci
  renderuje Ansible do `dns.data_path/adguard/conf/AdGuardHome.yaml`, mimo
  adresář stacku. Používá veřejné upstream resolvery, ne sám sebe.
- **Resolver DNS VM:** vlastní `/etc/resolv.conf` VM používá veřejné resolvery,
  aby rozbitá konfigurace AdGuardu nemohla shodit DNS samotné VM.
- **Backendy:** Traefik routery v
  [`docker/dns/traefik/dynamic.yml`](../../docker/dns/traefik/dynamic.yml)
  odkazují na `cloud_storage.network.ip` a `monitoring.ip`.

Příklady na této stránce používají `home.rehacek.dev`. Nahraďte ho vaší
`dns.domain`. Doména je statická v konfiguraci Traefiku: pokud změníte
`dns.domain`, aktualizujte `traefik/traefik.yml`, `traefik/dynamic.yml` a
šablonu AdGuardu.

## Jednorázové nastavení

### 1. Cloudflare API token pro vaši zónu

Traefik vytváří a odstraňuje `_acme-challenge` TXT záznamy ve vaší Cloudflare
zóně pro získání wildcard certifikátu. Pro lokální doménu nejsou potřeba žádné
veřejné DNS záznamy; zóna už musí být v Cloudflare aktivní.

1. Otevřete [Cloudflare dashboard](https://dash.cloudflare.com/) a přihlaste se.
2. Přejděte do **My Profile → API Tokens**.
3. Klikněte na **Create Token**.
4. Vyberte šablonu **Edit zone DNS** nebo vytvořte vlastní token.
5. Nastavte oprávnění:
   - `Zone` → `DNS` → `Edit`
   - `Zone` → `Zone` → `Read`
6. Nastavte **Zone Resources** na `Include → Specific zone → <vaše zóna>`.
7. Volitelně omezte **Client IP Address Filtering** na vaši síť a egress GitHub
   Actions.
8. Token vytvořte a zkopírujte; zobrazí se jen jednou.

Uložte ho do `config/secrets.enc.yaml`:

```bash
sops config/secrets.enc.yaml
```

CD workflow hodnotu dešifruje a předá Traefiku jako `CF_DNS_API_TOKEN`. Ansible
ji zapíše do generovaného `.env` na DNS VM s právy `0600`. Token můžete kdykoli
odvolat v Cloudflare, aktualizovat šifrovanou hodnotu a znovu nasadit.

### 2. Admin heslo AdGuard Home

Nastavte silné heslo jako `adguard_admin_password` v `config/secrets.enc.yaml`:

```bash
sops config/secrets.enc.yaml
```

Admin uživatel je `admin`. Přihlaste se na `https://adguard.<dns.domain>` nebo
`http://<dns-ip>:3000`. Ansible při každém běhu vyrenderuje bcrypt hash do
konfigurace AdGuardu; plaintext existuje jen v šifrovaném souboru.

### 3. DNS v LAN: namiřte klienty na AdGuard

AdGuard pomůže jen klientům, kteří ho používají jako svůj DNS server. Změňte
nastavení DHCP DNS na routeru, aby rozdávalo adresu DNS VM, nebo nastavte DNS
na jednotlivých klientech.

1. Otevřete admin stránku routeru (často `http://10.10.10.1` nebo port pro
   správu).
2. Najděte **DHCP → LAN → DNS server(s)**. Některé routery to nazývají
   **Network → DHCP & DNS → DHCP Options / DNS**.
3. Nastavte primární DNS server na adresu DNS VM (`dns.ip`). Sekundární může
   být router nebo `1.1.1.1`, ale DNS VM nechte první.
4. Uložte a aplikujte.
5. Obnovte DHCP lease nebo znovu připojte klienty. Klienti se statickou IP
   musí DNS server nastavit ručně.
6. Vyhněte se DNS smyčce: upstream AdGuardu je `1.1.1.1` / `9.9.9.9`, ne router.
   Nenastavujte upstream routeru zpátky na AdGuard.

Proxmox hostitel a VM mohou ponechat stávající DNS; tato změna je pro klienty v
LAN.

### 4. E-mail Let's Encrypt (volitelné)

`dns.acme_email` v `config/infra.yaml` dostává upozornění na expiraci. Nemusí to
být DNS záznam. Změňte ho a znovu spusťte nasazení.

### 5. Model přístupu

DNS VM používá stejný model přístupu jako ostatní Alpine VM. Vytvoří se `admin`
a `deployer`, `alpine` se zamkne, root SSH se vypne a heslo roota pro konzoli se
nastaví z `vm_root_password_hash`. SSH je jen na klíč. Viz
[Provoz](operations.md#model-přístupu).

## Ověření

Z klienta v LAN používajícího DNS VM jako resolver:

```bash
nslookup immich.home.rehacek.dev 10.10.10.33
nslookup files.home.rehacek.dev 10.10.10.33
curl -v https://immich.home.rehacek.dev
curl -v https://files.home.rehacek.dev
curl -v https://adguard.home.rehacek.dev
curl -v https://grafana.home.rehacek.dev
curl -v https://uptime.home.rehacek.dev
```

Na DNS VM:

```bash
cd /opt/dns
docker compose ps
docker compose logs --tail=100 traefik
docker compose logs --tail=100 adguardhome
```

| Příznak | Pravděpodobná příčina |
| --- | --- |
| Chyba Traefik ACME | `cf_dns_api_token` chybí, je neplatný nebo nemá `Zone:DNS:Edit`. |
| `NXDOMAIN` pro `*.dns.domain` | Klienti nepoužívají DNS VM nebo je rewrite v AdGuardu vypnutý. |
| Varování certifikátu | Wildcard certifikát se ještě vydává; zkontrolujte logy Traefiku. |
| UI AdGuardu je nedostupné | Zkontrolujte mapování `:3000` a logy kontejneru. |

## Budoucí veřejné služby

Současné nastavení implementuje jen lokální split-horizon. Plánovaný tvar pro
služby, které musí fungovat i vzdáleně, nechává lokální přístup přímý a používá
Cloudflare jen jako veřejnou cestu.

**Doporučeno: [Cloudflare Tunnel](https://developers.cloudflare.com/cloudflare-one/connections/connect-networks/).**
Žádná veřejná IP ani port forwarding.

1. Vytvořte tunel v Cloudflare dashboardu nebo pomocí
   `cloudflared tunnel create` a zkopírujte token tunelu.
2. Spusťte `cloudflared` na DNS VM nebo jinde v síti. Origin namiřte na
   `https://<dns-ip>:443` (Traefik) s názvem origin serveru odpovídajícím
   veřejnému hostname, nebo na `http://<dns-ip>:80`.
3. Přidejte veřejný DNS záznam pro službu (CNAME na
   `<UUID>.cfargotunnel.com`, proxy), nebo ho nechte tunel přidat.
4. Přidejte Traefik router pro veřejný hostname v `dynamic.yml` odkazující na
   službu. Traefik pro něj může získat certifikát se stejným Cloudflare tokenem,
   nebo tunel může předávat TLS průhledně.
5. Přidejte rewrite v AdGuardu pro veřejný hostname na DNS VM, aby lokální
   klienti obcházeli Cloudflare úplně.
6. Lokální služby (`*.dns.domain`) nechte bez proxy a bez tunelu.

V tu chvíli budete potřebovat token Cloudflare Tunnel, veřejný hostname pod vaší
zónou a rozhodnutí, zda TLS ukončuje Traefik nebo Cloudflare.

## Přehled tajných hodnot

| Šifrovaná hodnota | Použití |
| --- | --- |
| `cf_dns_api_token` | Traefik Let's Encrypt DNS-01 přes Cloudflare. |
| `adguard_admin_password` | Admin login AdGuard Home; renderuje se jako bcrypt. |
| `cloud_storage_deploy_ssh_key` | Přístup k DNS VM. |
| `vm_root_password_hash` | Heslo roota pro konzoli DNS VM. |

Nastavení v `config/infra.yaml`: `dns.id`, `dns.name`, `dns.datastore`,
`dns.bootstrap_user`, `dns.ip`, `dns.cpu_cores`, `dns.memory_mb`, `dns.disk_gb`,
`dns.deploy.path`, `dns.data_path`, `dns.domain`, `dns.acme_email`. Viz
[Konfigurace](configuration.md#dns).

## Související

- [Konfigurace](configuration.md#dns)
- [Docker](docker.md#dns-stack)
- [Odstraňování problémů](troubleshooting.md)
- [Provoz](operations.md#model-přístupu)
