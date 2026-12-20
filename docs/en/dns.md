# DNS and ingress

The `dns` VM runs [AdGuard Home](https://github.com/AdguardTeam/AdGuardHome) for
split-horizon DNS and [Traefik](https://traefik.io/traefik/) for local TLS
termination and routing. It is provisioned by Terraform, configured by
[`ansible/dns.yml`](../../ansible/dns.yml), and runs the stack in
[`docker/dns/`](../../docker/dns/).

## Architecture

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

- **Split horizon:** local names resolve to the DNS VM (Traefik), and local
  traffic goes directly there. It does not go through Cloudflare DNS.
- **Local-only names:** `dns.domain` and `*.dns.domain` are served only by
  AdGuard. No public DNS records are needed for the local domain.
- **TLS:** Traefik requests a wildcard certificate for `dns.domain` and
  `*.dns.domain` from [Let's Encrypt](https://letsencrypt.org/) using the
  **Cloudflare DNS-01** challenge. The certificate is stored in the
  `traefik-acme` Docker volume.
- **AdGuard:** runs DNS on `:53` and the admin UI on `:3000`. Its configuration
  is rendered by Ansible to `dns.data_path/adguard/conf/AdGuardHome.yaml`,
  outside the stack directory. It uses public upstream resolvers, not itself.
- **DNS VM resolvers:** the VM's own `/etc/resolv.conf` uses public resolvers so
  a broken AdGuard configuration cannot take the VM's DNS down.
- **Backends:** the Traefik routers in
  [`docker/dns/traefik/dynamic.yml`](../../docker/dns/traefik/dynamic.yml) point at
  `cloud_storage.network.ip` and `monitoring.ip`.

The examples on this page use `home.rehacek.dev`. Replace it with your
`dns.domain`. The domain is static in the Traefik configuration: if you change
`dns.domain`, update `traefik/traefik.yml`, `traefik/dynamic.yml`, and the
AdGuard template.

## One-time setup

### 1. A Cloudflare API token for your zone

Traefik creates and removes `_acme-challenge` TXT records in your Cloudflare
zone to obtain the wildcard certificate. No public DNS records for the local
domain are required; the zone must already be active in Cloudflare.

1. Open the [Cloudflare dashboard](https://dash.cloudflare.com/) and log in.
2. Go to **My Profile → API Tokens**.
3. Click **Create Token**.
4. Choose the **Edit zone DNS** template, or create a custom token.
5. Set permissions:
   - `Zone` → `DNS` → `Edit`
   - `Zone` → `Zone` → `Read`
6. Set **Zone Resources** to `Include → Specific zone → <your zone>`.
7. Optionally restrict **Client IP Address Filtering** to your network and
   GitHub Actions egress.
8. Create the token and copy it; it is shown once.

Store it in `config/secrets.enc.yaml`:

```bash
sops config/secrets.enc.yaml
```

The CD workflow decrypts the value and passes it to Traefik as
`CF_DNS_API_TOKEN`. Ansible writes it to the generated `.env` on the DNS VM with
mode `0600`. Revoke the token in Cloudflare at any time, update the encrypted
value, and redeploy.

### 2. AdGuard Home admin password

Set a strong password as `adguard_admin_password` in `config/secrets.enc.yaml`:

```bash
sops config/secrets.enc.yaml
```

The admin user is `admin`. Log in at `https://adguard.<dns.domain>` or
`http://<dns-ip>:3000`. Ansible renders a bcrypt hash into AdGuard's
configuration on every run; the plaintext exists only in the encrypted file.

### 3. LAN DNS: point clients at AdGuard

AdGuard only helps clients that use it as their DNS server. Change your router's
DHCP DNS setting to hand out the DNS VM address, or set DNS on individual
clients.

1. Open your router admin page (often `http://10.10.10.1` or a management port).
2. Find **DHCP → LAN → DNS server(s)**. Some routers call it
   **Network → DHCP & DNS → DHCP Options / DNS**.
3. Set the primary DNS server to the DNS VM address (`dns.ip`). A secondary can
   be the router or `1.1.1.1`, but keep the DNS VM first.
4. Save and apply.
5. Renew DHCP leases or reconnect clients. Static-IP clients must set the DNS
   server manually.
6. Avoid a DNS loop: AdGuard's upstream is `1.1.1.1` / `9.9.9.9`, not the
   router. Do not point the router's upstream back at AdGuard.

The Proxmox host and the VMs can keep their current DNS; this change is for LAN
clients.

### 4. Let's Encrypt email (optional)

`dns.acme_email` in `config/infra.yaml` receives expiry notices. It does not
need to be a DNS record. Change it and rerun the deployment.

### 5. Access model

The DNS VM uses the same access model as the other Alpine VMs. `admin` and
`deployer` are created, `alpine` is locked, root SSH is disabled, and the root
console password is set from `vm_root_password_hash`. SSH is key-only. See
[Operations](operations.md#access-model).

## Verify

From a LAN client using the DNS VM as its resolver:

```bash
nslookup immich.home.rehacek.dev 10.10.10.33
nslookup files.home.rehacek.dev 10.10.10.33
curl -v https://immich.home.rehacek.dev
curl -v https://files.home.rehacek.dev
curl -v https://adguard.home.rehacek.dev
curl -v https://grafana.home.rehacek.dev
curl -v https://uptime.home.rehacek.dev
```

On the DNS VM:

```bash
cd /opt/dns
docker compose ps
docker compose logs --tail=100 traefik
docker compose logs --tail=100 adguardhome
```

| Symptom | Likely cause |
| --- | --- |
| Traefik ACME error | `cf_dns_api_token` is missing or invalid, or lacks `Zone:DNS:Edit`. |
| `NXDOMAIN` for `*.dns.domain` | Clients are not using the DNS VM, or the AdGuard rewrite is disabled. |
| Certificate warning | The wildcard certificate is still being issued; check Traefik logs. |
| AdGuard UI unreachable | Check the `:3000` mapping and the container logs. |

## Future public services

The current setup implements local split-horizon only. The planned shape for
services that must also work remotely keeps local access direct and uses
Cloudflare only as the public path.

**Recommended: [Cloudflare Tunnel](https://developers.cloudflare.com/cloudflare-one/connections/connect-networks/).**
No public IP and no port forwarding.

1. Create a tunnel in the Cloudflare dashboard or with
   `cloudflared tunnel create`, and copy the tunnel token.
2. Run `cloudflared` on the DNS VM or elsewhere inside the network. Point the
   origin at `https://<dns-ip>:443` (Traefik) with the origin server name
   matching the public hostname, or at `http://<dns-ip>:80`.
3. Add a public DNS record for the service (CNAME to
   `<UUID>.cfargotunnel.com`, proxied), or let the tunnel add it.
4. Add a Traefik router for the public hostname in `dynamic.yml` pointing at the
   service. Traefik can obtain a certificate for it with the same Cloudflare
   token, or the tunnel can pass TLS through.
5. Add an AdGuard rewrite for the public hostname to the DNS VM so local clients
   skip Cloudflare entirely.
6. Keep local-only services (`*.dns.domain`) unproxied and untunneled.

At that point you need a Cloudflare Tunnel token, a public hostname under your
zone, and a decision whether Traefik or Cloudflare terminates TLS.

## Secrets reference

| Encrypted value | Used for |
| --- | --- |
| `cf_dns_api_token` | Traefik Let's Encrypt DNS-01 via Cloudflare. |
| `adguard_admin_password` | AdGuard Home admin login; rendered as bcrypt. |
| `cloud_storage_deploy_ssh_key` | Access to the DNS VM. |
| `vm_root_password_hash` | Root console password on the DNS VM. |

Settings in `config/infra.yaml`: `dns.id`, `dns.name`, `dns.datastore`,
`dns.bootstrap_user`, `dns.ip`, `dns.cpu_cores`, `dns.memory_mb`, `dns.disk_gb`,
`dns.deploy.path`, `dns.data_path`, `dns.domain`, `dns.acme_email`. See
[Configuration](configuration.md#dns).

## Related

- [Configuration](configuration.md#dns)
- [Docker](docker.md#dns-stack)
- [Troubleshooting](troubleshooting.md)
- [Operations](operations.md#access-model)
