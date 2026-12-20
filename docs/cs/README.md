# Dokumentace

**Jazyk / Language:** [English](../en/README.md) · Čeština

Dokumentace pro on-prem DevOps stack. Podle níže uvedených cest pro čtení
najdete postup nastavení, detaily implementace, provozní postupy nebo popis
jednotlivých komponent.

## Cesty pro čtení

| Chcete… | Začněte zde |
| --- | --- |
| Nastavit homelab od nuly | [Začínáme](getting-started.md) → [Konfigurace](configuration.md) |
| Změnit VM, síťovou hodnotu nebo tajnou hodnotu | [Konfigurace](configuration.md) |
| Pochopit repozitář | [Architektura](architecture.md) |
| Pochopit automatizaci | [CI/CD](ci-cd.md) → [Terraform](terraform.md) → [Ansible](ansible.md) → [Docker](docker.md) |
| Přidat další VM, LXC nebo službu | [Přidání VM nebo LXC](add-host.md) |
| Použít jiný cloudový obraz | [Přidání obrazu VM](add-image.md) |
| Provozovat stack nebo řešit obnovu | [Provoz](operations.md) → [Odstraňování problémů](troubleshooting.md) |
| Přispět změnou | [Přispívání](contributing.md) |

## Nastavení

| Dokument | Obsah |
| --- | --- |
| [Začínáme](getting-started.md) | Předpoklady, první nastavení, první nasazení a ověření. |
| [Konfigurace](configuration.md) | Všechny hodnoty v `config/infra.yaml`, JSON schema a tajné hodnoty v SOPS. |
| [DNS](dns.md) | Split-horizon DNS, AdGuard Home, Traefik, Cloudflare token a DNS v LAN. |

## Vnitřní fungování

| Dokument | Obsah |
| --- | --- |
| [Architektura](architecture.md) | Komponenty, síťový provoz, uspořádání repozitáře a návrhová rozhodnutí. |
| [CI/CD](ci-cd.md) | Workflow pro validaci a nasazení, detekce změn a runnery. |
| [Terraform](terraform.md) | Provideři, prostředky VM a LXC, profily cloudových obrazů a výstupy. |
| [Ansible](ansible.md) | Inventory, playbooky, společné vzory a lokální spuštění. |
| [Docker](docker.md) | Compose stacky, konfigurace služeb, volumes a nasazování. |

## Komponenty

| Dokument | Hostitel | Obsah |
| --- | --- | --- |
| [Cloud storage](cloud-storage.md) | VM `cloud-storage` | Immich, FileBrowser Quantum a uspořádání úložiště. |
| [DNS a ingress](dns.md) | VM `dns` | AdGuard Home, Traefik, lokální certifikáty a směrování. |
| [Monitoring](monitoring.md) | LXC `monitoring` | Grafana, Prometheus, Uptime Kuma a předpřipravené dashboardy. |

## Návody

| Dokument | Obsah |
| --- | --- |
| [Přidání VM nebo LXC](add-host.md) | Přidání hostitele od začátku do konce: config, schema, Terraform, Ansible, Docker a CD. |
| [Přidání obrazu VM](add-image.md) | Vytvoření profilu cloudového obrazu, přepnutí šablony a vlastní šablona. |

## Provoz

| Dokument | Obsah |
| --- | --- |
| [Provoz](operations.md) | Model přístupu, SSH klíče, rotace tajných hodnot, Terraform state, ZFS, zálohy a obnova. |
| [Odstraňování problémů](troubleshooting.md) | Běžné chyby nasazení, SSH, DNS a kontejnerů. |
| [Přispívání](contributing.md) | Lokální validace, konvence větví a commitů a standardy dokumentace. |

## Jazyk

Angličtina je výchozí a kanonickou verzí dokumentace. Tento český překlad
zrcadlí strukturu `docs/en/` se stejnými názvy souborů; viz
[jazyková pravidla](../README.md#adding-a-language). Původní český projektový
plán je v [`wbs.md`](wbs.md). Anglické README je v
[`README.md`](../../README.md), české v [`README.cs.md`](../../README.cs.md).
