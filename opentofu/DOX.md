# opentofu

## Purpose
OpenTofu configuration for the homelab: one root per managed system, plus shared modules and data.

## Ownership
Owns `catalog/` and the conventions shared by every root. Each root (`proxmox/`, `cloudflare/`, `opnsense/`) owns its own config, state and variables. Reusable module internals are owned by ./modules.

## Local Contracts
- One root per system, each a sibling folder here, applied independently. Never nest a root inside another, and never merge roots.
- State: every root uses the Backblaze B2 S3 backend (`homelab-infra` bucket) with its own key `tf-state/<root>.tfstate`. Never share a key between roots.
- Encryption: every root enforces client-side AES-GCM state encryption via `pbkdf2_passphrase`. Never disable `enforced` or commit local state.
- Secrets come from each root's `*.tfvars` or `.envrc` (B2 credentials as `AWS_*`, provider tokens as env or `TF_VAR_*`). Both are gitignored. Never commit them.
- Roots don't read each other's state. Shared, non-secret data lives in `catalog/` and is read with `yamldecode(file("${path.module}/../catalog/<file>.yaml"))`.
- `catalog/services.yaml` is the single list of internal DNS names under `domain`:
  - `hosts` maps a name to its LAN IP.
  - `services` maps a name to a key in `hosts` (the host that serves it, usually through NPM).
  - Add or rename internal services here, not by hand on the consuming system.
- `catalog/networks.yaml` holds the subnets per OPNsense interface ID and the `private` (RFC1918) ranges. ../opnsense and ../proxmox firewall rules read it.

## Verification
- `tofu fmt -check -recursive` from this folder.
- In each root: `tofu validate`, and review `tofu plan` before any apply.

## Feature Map
- **Internal service catalog** — internal domain, host IPs, and which host serves each service. Start: `catalog/services.yaml`. Consumed by ./opnsense and ./proxmox.
- **Network catalog** — subnets and private ranges for firewall rules. Start: `catalog/networks.yaml`. Consumed by ./opnsense and ./proxmox.

## Child DOX Index
- proxmox/ — root (own state): Proxmox VMs on node `pve` and the prod VM firewall.
- cloudflare/ — root (own state): Cloudflare Tunnel and Zero Trust WARP device access.
- opnsense/ — root (own state): OPNsense Unbound DNS overrides and firewall rules, generated from the catalog.
- modules/ — reusable modules, grouped by provider.
