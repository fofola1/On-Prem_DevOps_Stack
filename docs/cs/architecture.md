# Architektura

**Jazyk / Language:** [English](../en/architecture.md) · Čeština

Tato stránka vysvětluje, jak je repozitář poskládaný: které komponenty běží kde,
jak se změna dostane z Gitu na hostitele a která návrhová rozhodnutí drží
nastavení reprodukovatelné. Pokyny k nastavení jsou v [Začínáme](getting-started.md)
a [Konfiguraci](configuration.md).

## Přehled systému

```mermaid
flowchart TB
    subgraph GitHub["GitHub"]
        Repo["Repository<br/>code · config · encrypted secrets"]
        CI["CI - Validate"]
        CD["CD - Deploy to Proxmox"]
        State["Cloudflare R2<br/>Terraform state"]
    end

    subgraph Proxmox["Proxmox VE host"]
        Template["Managed cloud template"]
        CS["cloud-storage VM<br/>Immich · FileBrowser"]
        DNS["dns VM<br/>AdGuard Home · Traefik"]
        MON["monitoring LXC<br/>Grafana · Prometheus · Uptime Kuma"]
        PG["playground VM"]
    end

    Repo --> CI
    CI -->|po úspěšném běhu na main| CD
    CD -->|Terraform| Proxmox
    CD -->|Ansible over SSH| Proxmox
    CD <--> State
    Template -.->|clone| CS
    Template -.->|clone| DNS
    LAN["LAN clients"] -->|DNS :53| DNS
    LAN -->|HTTPS :443| DNS
    DNS -->|proxy :2283 / :8080| CS
    MON -->|health checks| CS
```

Vše se spravuje z repozitáře. Proxmox hostitel ani guesti nejsou vystaveni do
veřejného internetu; CI se k nim dostane přes [Tailscale](https://tailscale.com/)
a Proxmox hostitele používá jako SSH jump host.

## Vrstvy

| Vrstva | Nástroj | Odpovědnost | Podrobně v |
| --- | --- | --- | --- |
| Infrastruktura | [Terraform](https://developer.hashicorp.com/terraform) + [bpg/proxmox](https://registry.terraform.io/providers/bpg/proxmox/latest) | Cloudové obrazy, definice VM a LXC, statická síť. | [Terraform](terraform.md) |
| Konfigurace | [Ansible](https://docs.ansible.com/) + [community.docker](https://docs.ansible.com/ansible/latest/collections/community/docker/) | Uživatelé, zpevnění SSH, DNS, Docker Engine, Compose stacky. | [Ansible](ansible.md) |
| Workloady | [Docker Compose](https://docs.docker.com/compose/) | Immich, FileBrowser, AdGuard, Traefik, Grafana, Prometheus, Uptime Kuma. | [Docker](docker.md) |
| Automatizace | [GitHub Actions](https://docs.github.com/actions) | Validace, plán/apply, nasazení, detekce změn. | [CI/CD](ci-cd.md) |
| Tajné hodnoty | [SOPS](https://github.com/getsops/sops) + [age](https://github.com/FiloSottile/age) | Jeden šifrovaný soubor, jedno GitHub tajemství. | [Konfigurace](configuration.md#configsecretsencyaml) |

## Hostitelé

| Hostitel | Typ | ID | Adresa | Běží na něm |
| --- | --- | --- | --- | --- |
| `cloud-storage` | VM, Alpine šablona | `cloud_storage.id` | `cloud_storage.network.ip` | [Immich](cloud-storage.md#immich), [FileBrowser Quantum](cloud-storage.md#filebrowser-quantum). |
| `playground` | VM, existující Debian šablona | `playground.id` | `playground.ip` | Odkladiště pro pokusy; jen Docker. |
| `monitoring` | Neprivilegovaný LXC, Debian 12 | `monitoring.id` | `monitoring.ip` | [Grafana, Prometheus, Uptime Kuma](monitoring.md). |
| `dns` | VM, Alpine šablona | `dns.id` | `dns.ip` | [AdGuard Home a Traefik](dns.md). |

Adresy a ID jsou hodnoty v `config/infra.yaml`, takže výše uvedená tabulka
ukazuje klíč místo pevně zapsané adresy. Výchozí hodnoty v repozitáři používají
`10.10.10.31` pro cloud storage, `10.10.10.33` pro DNS, `10.10.10.39` pro
playground a `10.10.10.40` pro monitoring.

## Průchod požadavku

### Lokální HTTPS

1. Klient v LAN používá DNS VM jako resolver.
2. [AdGuard Home](https://github.com/AdguardTeam/AdGuardHome) přepíše
   `dns.domain` a `*.dns.domain` na adresu DNS VM.
3. [Traefik](https://traefik.io/traefik/) ukončí TLS s wildcard certifikátem od
   [Let's Encrypt](https://letsencrypt.org/) a požadavek nasměruje na Cloud
   Storage VM.
4. Compose stack obslouží požadavek na cílovém portu.

Split-horizon návrh je popsaný v [DNS](dns.md). Veřejný přístup zatím není
implementovaný; stránka DNS popisuje plánovanou cestu přes Cloudflare Tunnel.

### Změna kódu

```mermaid
sequenceDiagram
    participant Dev as Developer
    participant GH as GitHub Actions
    participant TF as Terraform
    participant PX as Proxmox
    participant AN as Ansible
    participant DK as Docker

    Dev->>GH: push / pull request
    GH->>GH: CI validation
    GH->>TF: plan (po CI na main nebo ručním spuštění)
    TF-->>GH: encrypted plan artifact
    GH->>TF: apply reviewed plan
    TF->>PX: create or update VMs / LXC
    GH->>AN: run playbooks
    AN->>PX: configure guests over SSH
    AN->>DK: copy stacks and reconcile Compose
```

Detekce změn rozhoduje, které fáze se spustí. Změna v Terraformu nebo
`config/` spustí plán a apply; změna v Ansible nebo Dockeru přeskočí Terraform
a spustí deploy job; změna jen v Dockeru pořád projde Ansiblem, protože právě
Ansible stacky kopíruje a sladuje. Viz [CI/CD](ci-cd.md).

## Uspořádání repozitáře

| Cesta | Odpovědnost |
| --- | --- |
| `.github/workflows/ci.yml` | Znovupoužitelné validační kontroly při pushi do `main` a volané pull requesty. |
| `.github/workflows/ci-pr.yml` | Volající workflow pro validační kontroly a Proxmox preflight u pull requestů. |
| `.github/workflows/deploy.yml` | Detekce změn, Terraform plan/apply, Ansible nasazení. |
| `.github/actions/` | Složené akce: tajné hodnoty, připojení k Proxmoxu, Ansible toolchain. |
| `.github/versions.env` | Připnuté verze nástrojů pro CI a CD. |
| `terraform/` | Provider, state backend, prostředky VM/LXC, profily obrazů. |
| `ansible/inventory/proxmox.yml` | Skupiny hostitelů; adresy se načítají z `config/infra.yaml`. |
| `ansible/*.yml` | Jeden playbook pro každou roli hostitele. |
| `ansible/templates/AdGuardHome.yaml.j2` | Konfigurace AdGuardu renderovaná na DNS VM. |
| `docker/cloud-storage/` | Stack Immich a FileBrowser. |
| `docker/dns/` | Stack AdGuard Home a Traefik. |
| `docker/monitoring/` | Stack Grafana, Prometheus a Uptime Kuma. |
| `config/infra.yaml` | Commitované hodnoty infrastruktury. |
| `config/infra.schema.json` | JSON Schema vynucované CI. |
| `config/secrets.enc.yaml` | Přihlašovací údaje šifrované SOPS. |
| `config/ssh/admin/` | Commitované veřejné klíče správce. |
| `config/ssh/known_hosts` | Připnutý klíč Proxmox hostitele. |
| `scripts/` | Pomocné skripty pro bootstrap, host klíče, report stavu a validaci. |
| `prepare-proxmox.sh` | Interaktivní nastavení a opakování hostitele (root nebo admin přes SSH). |
| `prepare-proxmox-remote.sh` | Nastavení na hostiteli spouštěné přes SSH. |
| `docs/` | Dokumentace; angličtina v `docs/en/`, čeština v `docs/cs/`. |

## Návrhová rozhodnutí

### Jeden commitovaný zdroj pravdy

Fyzické hodnoty (node, adresy, velikosti, přístupoví uživatelé) jsou
commitované v `config/infra.yaml`. GitHub proměnné obsahují jen hodnoty
specifické pro workflow. Terraform soubor načítá přes `yamldecode()` a Ansible
ho načítá přes inventory. CI soubor validuje proti JSON Schema, takže překlep
se zachytí ještě před nasazením.

### Tajné hodnoty nejsou ve workflow YAML

Všechny přihlašovací údaje jsou v jednom SOPS souboru. Terraform ho dešifruje
providerem `carlpett/sops`, Ansible používá lookup `community.sops.sops` a akce
`load-secrets` exportuje hodnoty, které workflow potřebují. V GitHubu je uložený
jen `SOPS_AGE_KEY`.

### Zkontrolovaný plán je plán, který se aplikuje

Plan job zašifruje `tfplan` pomocí age a nahraje jen šifrovaný artefakt. Apply
job ho dešifruje a aplikuje přesně ten plán. Nešifrovaný plán nikdy neopustí
runner.

### Host klíče jsou připnuté

Klíč Proxmox hostitele je commitovaný a jeho fingerprint je zašifrovaný v SOPS
souboru. Akce připojení selže, pokud klíč nesouhlasí. Klíče guestů se zjišťují
přes ověřený Proxmox jump host.

### Obrazy jsou profily, ne binárky

Cloudové obrazy jsou velké binární artefakty a nejsou uložené v Gitu. Každý
obraz popisuje malý YAML profil v `terraform/templates/` s URL, checksumem a
VMID šablony. Terraform vybraný profil stáhne a ověří. Přidání obrazu
nevyžaduje změnu workflow. Viz [Přidání obrazu VM](add-image.md).

### Statické adresy, explicitní DNS

Každý guest dostane statickou adresu. Protože cloud-init se nemůže dozvědět DNS
z DHCP, Terraform nastaví resolvery explicitně a Ansible zapíše
`/etc/resolv.conf`. DNS VM používá veřejné resolvery, aby rozbitá konfigurace
AdGuardu nemohla shodit její vlastní DNS.

## Související

- [CI/CD](ci-cd.md) pro vnitřnosti pipeline.
- [Terraform](terraform.md), [Ansible](ansible.md) a [Docker](docker.md) pro
  jednotlivé vrstvy.
- [Provoz](operations.md) pro přístup, state a obnovu.
