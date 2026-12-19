# opentofu/cloudflare

Sub-root: separate OpenTofu root with its own state, applied independently of the other roots in ../.

## Purpose
Cloudflare config: the cloudflared tunnel with its public hostnames, Access login in front of selected public hostnames, and Zero Trust device-restricted access to internal services over WARP.

## Ownership
Owns every file in this folder. The cloudflared connector container is deployed by ../../ansible (`install_cloudflared.yaml`). Inherits all parent rules and adds the ones below.

## Local Contracts
- Run from this folder: `tofu init`, `tofu plan -var-file=cloudflare.tfvars`, `tofu apply -var-file=cloudflare.tfvars`.
- Provider: `cloudflare/cloudflare`, pinned to an exact version in `main.tofu`.
- State: same B2 bucket and encryption as ../, key `tf-state/cloudflare.tfstate`. Never share a state key with the Proxmox root.
- Secrets: `cloudflare_api_token` and `pbkdf2_passphrase` go in env (`TF_VAR_*` in `.envrc`). Account values go in `cloudflare.tfvars`, copied from `cloudflare.tfvars.example`. Both are gitignored.
- API token scopes: Account: Cloudflare Tunnel Edit, Zero Trust Edit, Access: Apps and Policies Edit; Zone: DNS Edit.
- Access model:
  - Public hostnames (`public_ingress`) are open to the internet unless listed in `access_apps`. Those get a self-hosted Access app whose only policy allows One-time PIN login from `emails` (default `allowed_emails`). Every admin GUI on a public hostname must be listed in `access_apps`.
  - Internal services have **no public hostnames**. They are reachable only through `private_routes` (single-host CIDRs: NPM and the PROD gateway DNS 192.168.7.1, each with an allowed port list), and only from WARP devices enrolled with an `allowed_emails` address.
  - Gateway network policies are evaluated in precedence order: block devices that fail the serial check (1000, only when `device_serials` is non-empty), allow owner emails on each route's `ports` (2000), block everything else on those hosts (3000).
  - The serial check blocks phones too: Android devices are blocked unless their serial is in `device_serials`. Leave `device_serials` empty to gate by enrollment and identity alone.
- Prerequisite (dashboard, not managed here): Traffic Controls → Traffic Settings → "Allow Secure Web Gateway to proxy traffic" with TCP and UDP enabled. Private routing depends on it. `cloudflare_zero_trust_device_settings` rejects updates on this account, so it is left unmanaged.
- Default device profile uses split-tunnel include mode with only `private_routes`. Local Domain Fallback sends `internal_domain` to `internal_dns_servers`.
- `home_network` (optional): the LAN-only TLS beacon from `../../ansible/install_warp_beacon.yaml` (port 3333), which prints its `tls_sockaddr` and `sha256`. When a device can reach it, the "Home LAN" profile switches WARP to posture-only mode, so internal services keep working over the LAN during an internet outage. The beacon port must never be in any route's `ports`, or away-from-home devices would detect "home" through the tunnel.
- Gateway expressions are normalized by the API. If `plan` shows a perpetual diff on `traffic`, `identity` or `device_posture`, match the code to the stored form.
- Network prerequisite: cloudflared runs on `docker_prod`, so every `private_routes` IP must be reachable from prod. Keep DNS on the PROD gateway (allowed by ../opnsense `prod_dns`); prod → LAN is blocked.
- Adopting an existing dashboard tunnel: import it before the first apply, then confirm `plan` shows no changes to it:
  - `tofu import -var-file=cloudflare.tfvars cloudflare_zero_trust_tunnel_cloudflared.this <account_id>/<tunnel_id>`
  - `tofu import -var-file=cloudflare.tfvars cloudflare_zero_trust_tunnel_cloudflared_config.this <account_id>/<tunnel_id>`
  - `tofu import -var-file=cloudflare.tfvars 'cloudflare_dns_record.public["<fqdn>"]' <zone_id>/<record_id>`
  - If a "Warp Login App" already exists: `tofu import -var-file=cloudflare.tfvars cloudflare_zero_trust_access_application.warp_enrollment <account_id>/<app_id>`

## Verification
- `tofu fmt -check -recursive` and `tofu validate`. Review `tofu plan` before any apply.
- After apply: enroll a device with WARP. Off-LAN, `https://<svc>.internal.joshquinto.com` loads with WARP on and fails with WARP off. Blocks appear in the Gateway network logs.

## Feature Map
- **Cloudflare Tunnel** — remotely managed tunnel, public hostname ingress + CNAMEs, private network routes, connector token output. Start: `tunnel.tofu`. Files: `outputs.tofu`, `../../ansible/install_cloudflared.yaml`.
- **WARP device access** — enrollment policy, default and home profiles, Local Domain Fallback, serial posture check. Start: `devices.tofu`. Files: `variables.tofu`, `../../ansible/install_warp_beacon.yaml`.
- **Access for public hostnames** — Access app and allow policy for each `access_apps` hostname. Start: `access.tofu`. Files: `variables.tofu`.
- **Gateway network policies** — device/identity allow-block rules for `private_routes`. Start: `gateway.tofu`.
- **State backend & encryption** — B2 S3 backend with AES-GCM state encryption. Start: `main.tofu`.

## Child DOX Index
- (none)
