# Cloud storage

**Jazyk / Language:** [English](../en/cloud-storage.md) · Čeština

VM `cloud-storage` je hlavní datový hostitel. Provozuje
[Immich](https://immich.app/) pro fotky a videa a
[FileBrowser Quantum](https://github.com/gtsteffaniak/filebrowser) jako webového
správce souborů.

## Hostitel

| Vlastnost | Hodnota |
| --- | --- |
| Typ | VM naklonovaná ze spravované Alpine šablony (`cloud_storage.template`). |
| ID | `cloud_storage.id` |
| Adresa | `cloud_storage.network.ip` |
| Velikost | `terraform/variables.tf` (`vm_cpu_cores`, `vm_memory_mb`, `vm_disk_gb`). |
| Cesta stacku | `cloud_storage.deploy.path`, výchozí `/opt/docker`. |
| Playbook | [`ansible/cloud-storage.yml`](../../ansible/cloud-storage.yml). |

VM dostane statickou adresu a explicitní DNS. Cloud-init vytvoří výchozího
uživatele image s klíčem pro nasazení; pipeline ho jednou použije k vytvoření
účtu pro nasazení a Ansible pak uživatele image zamkne.

## Služby

| Služba | Upstream | Adresa | Data |
| --- | --- | --- | --- |
| Immich | [immich.app](https://immich.app/) | `http://<cloud-storage-ip>:2283` | `/tank/immich` |
| FileBrowser Quantum | [github.com/gtsteffaniak/filebrowser](https://github.com/gtsteffaniak/filebrowser) | `http://<cloud-storage-ip>:8080` | `/tank/filebrowser/folder`, `/tank/filebrowser/data` |

Obě služby jsou vystavené přímo na VM a přes Traefik na
`immich.<dns.domain>` a `files.<dns.domain>`, když je nastavené DNS. Viz
[DNS](dns.md).

### Immich

Stack spouští Immich, [Valkey](https://valkey.io/) jako Redis kompatibilní cache
a PostgreSQL image s rozšířeními, která Immich potřebuje. Kontejner Immich spustí
`prisma migrate deploy` před startem serveru, takže se schéma databáze aplikuje
automaticky.

Otevřete webové UI a dokončete úvodní nastavení pro vytvoření účtu správce.
Nahrávky jdou do `/tank/immich` uvnitř kontejneru na `/usr/src/app/upload`.

### FileBrowser Quantum

FileBrowser obsluhuje `/tank/filebrowser/folder` a ukládá svou databázi a
konfiguraci do `/tank/filebrowser/data`. Běží jako UID/GID `1000`; playbook
vytvoří cesty s tímto vlastnictvím a zapíše minimální `data/config.yaml`, pokud
neexistuje.

Otevřete UI a dokončete úvodní nastavení. První přihlašovací údaje a možnosti
konfigurace najdete v
[dokumentaci upstreamu](https://github.com/gtsteffaniak/filebrowser).

## Úložiště

Ve výchozím stavu jsou `/tank/immich` a `/tank/filebrowser` adresáře na disku
samotné VM. Chcete-li je uložit na Proxmox ZFS pool:

1. Vytvořte na VM zařízení virtiofs a odpovídající sdílené složky na Proxmox
   hostiteli.
2. V `config/infra.yaml` nastavte `cloud_storage.storage.virtiofs_shares: true`.
3. Spusťte nasazení.

Playbook pak načte modul `virtiofs`, připojí sdílené složky `immich` a
`filebrowser` a zachová stejné cesty. Repozitář sdílené složky na straně
hostitele nevytváří; nejdřív je nakonfigurujte v Proxmoxu.

> **Konflikty UID:** když je stejný pool připojený z více guestů, stejný soubor
> může mít různé vlastníky. Udržujte mapování UID/GID konzistentní a vyhněte se
> úpravám stejných souborů ze dvou hostitelů.

## Postup nasazení

```mermaid
sequenceDiagram
    participant CD as CD workflow
    participant TF as Terraform
    participant BS as bootstrap script
    participant AN as Ansible
    participant DK as Docker

    CD->>TF: clone template + static network
    CD->>BS: create deployer from alpine
    CD->>AN: cloud-storage.yml
    AN->>AN: users, SSH, packages, Docker
    AN->>AN: /tank paths + FileBrowser config
    AN->>DK: copy stack + docker compose up
```

## Záloha

Zálohujte:

- `/tank/immich` (fotoknihovnu);
- Docker volume `immich-postgres` (databázi);
- `/tank/filebrowser/folder` a `/tank/filebrowser/data`;
- `config/secrets.enc.yaml` a age klíč, aby se stack dal znovu vytvořit.

Compose soubor nastavuje `TZ=Etc/UTC`. Pokud potřebujete místní čas, změňte to v
`docker/cloud-storage/compose.yml`.

## Odstraňování problémů

- **FileBrowser nemůže zapisovat:** ověřte, že vlastnictví
  `/tank/filebrowser/folder` a `/tank/filebrowser/data` je `1000:1000`.
- **Migrace Immich selže:** zkontrolujte `docker compose logs immich` v deploy
  cestě; databáze musí být nejdřív zdravá.
- **Chybí virtiofs mount:** potvrďte sdílené složky na hostiteli a že
  `cloud_storage.storage.virtiofs_shares` je `true`, pak znovu spusťte playbook.
- **Nelze otevřít UI:** zkontrolujte adresu VM v `config/infra.yaml` a mapování
  portů v `docker/cloud-storage/compose.yml`.

Více v [Odstraňování problémů](troubleshooting.md).

## Související

- [Docker](docker.md#stack-cloud-storage)
- [Konfigurace](configuration.md#cloud_storage)
- [DNS](dns.md)
- [Provoz](operations.md#zálohy)
