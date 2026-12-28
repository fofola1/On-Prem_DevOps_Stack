# Přispívání

**Jazyk / Language:** [English](../en/contributing.md) · Čeština

Spustitelné zdroje (workflow, skripty, Terraform, Ansible a Docker soubory) jsou
zdrojem pravdy. Dokumentace s nimi musí zůstat v souladu.

## Lokální validace

Žádná testovací sada neexistuje; validační příkazy jsou ověřovací branou a
zrcadlí CI. Nainstalujte připnuté verze z
[`.github/versions.env`](../../.github/versions.env).

```bash
terraform -chdir=terraform fmt -check -recursive
terraform -chdir=terraform init -backend=false && terraform -chdir=terraform validate
check-jsonschema --schemafile config/infra.schema.json config/infra.yaml
ansible-lint ansible/
docker compose -f docker/cloud-storage/compose.yml config --quiet
docker compose -f docker/dns/compose.yml config --quiet
docker compose -f docker/monitoring/compose.yml config --quiet
bash scripts/validate-layout.sh
shellcheck scripts/*.sh prepare-proxmox.sh prepare-proxmox-remote.sh
actionlint
```

Nástroje a odkazy na upstream:

| Nástroj | Použití | Odkaz |
| --- | --- | --- |
| Terraform | Formátování, validace, plány. | [Terraform](https://developer.hashicorp.com/terraform) |
| check-jsonschema | Validuje `config/infra.yaml` proti schématu. | [check-jsonschema](https://github.com/python-jsonschema/check-jsonschema) |
| Ansible / ansible-lint | Lintování playbooků. | [Ansible](https://docs.ansible.com/), [ansible-lint](https://ansible.readthedocs.io/projects/lint/) |
| Docker Compose | Validace Compose souborů. | [Docker Compose](https://docs.docker.com/compose/) |
| ShellCheck | Lintování shell skriptů. | [ShellCheck](https://www.shellcheck.net/) |
| actionlint | Lintování workflow. | [actionlint](https://github.com/rhysd/actionlint) |

CI spouští tyto kontroly při pushi do `main` a u pull requestů do `main` a `dev`.
Viz [CI/CD](ci-cd.md#ci---validate).

## Větve a commity

- Větvěte z `dev` s typovým prefixem a krátkým kebab-case názvem:
  `feat/docs`, `fix/workflow-token-permissions`.
- Jako název pull requestu použijte název větve.
- Commity udržujte malé a logické, s krátkými zprávami v konvenčním stylu, jako
  `feat: add media VM` nebo `fix: rotate deployment key`.
- Neslučujte změny přes Git lokálně; otevřete PR a sloučte ho přes GitHub.

## Standardy dokumentace

### Struktura

- Angličtina je výchozí a je v `docs/en/`. Kořenový `README.md` zůstává krátký a
  odkazuje do dokumentace.
- Každá stránka začíná jedním H1 a krátkým úvodem.
- Nadpisy používejte ve formě věty a popisné názvy souborů v kebab-case.
- Stránky na sebe odkazujte relativními Markdown odkazy. Každá stránka by měla
  mít sekci **Související** nebo ekvivalentní odkazy zpět na relevantní stránky
  nastavení, kódu a provozu.
- Při přidání nebo přejmenování stránky aktualizujte
  [`docs/en/README.md`](README.md) a při změně uživatelské služby nebo vstupného
  bodu také kořenový [`README.md`](../../README.md).

### Zaměření stránek

- Stránky nastavení uvádějí, které hodnoty změnit, a pro detaily odkazují na
  interní dokumentaci.
- Interní stránky vysvětlují chování a pro příslušné hodnoty odkazují na
  [Konfiguraci](configuration.md).
- Odkazujte na kanonickou stránku místo kopírování jejích kroků nebo tabulek.

### Obsah

- Software odkazujte na jeho oficiální stránky nebo upstream dokumentaci, zejména
  v README a na stránkách nastavení.
- Cesty, příkazy, identifikátory a hodnoty dávejte do backticků.
- Používejte ohrazené code bloky s jazykem (`bash`, `yaml`, `json`, `hcl`,
  `mermaid`).
- Tabulky používejte pro přehledy hodnot, portů a souborů.
- Hodnoty v příkladech pocházejí z commitované konfigurace; nahraďte je zástupnými
  symboly nebo poznamenejte, že jde o příklady.
- Upřednostňujte relativní odkazy před line-number anchory; přežijí úpravy.
- Nevypisujte přihlašovací údaje, soukromé klíče ani nešifrované tajné hodnoty.

### Překlady

Angličtina je kanonická. Překlad přidejte pod `docs/<language-code>/` s kódem
ISO 639-1, použijte stejné názvy souborů a zaregistrujte ho v
[`docs/README.md`](../README.md) a v sekci jazyka v
[`docs/en/README.md`](README.md). Identifikátory, příkazy, cesty a code bloky
nechte v angličtině. Viz [jazyková pravidla](../README.md#adding-a-language).

## Přidání hostitele nebo služby

Postupujte podle [Přidání VM nebo LXC](add-host.md) a v rámci stejné změny
aktualizujte tabulku dokumentace a index komponent. Pro nový cloudový obraz viz
[Přidání obrazu VM](add-image.md).
