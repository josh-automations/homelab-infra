# opentofu/opnsense

Sub-root: separate OpenTofu root with its own state, applied independently of the other roots in ../.

## Purpose
OPNsense configuration: Unbound DNS host overrides and aliases for internal services, the firewall filter rules, and the Globe captive-portal failover pieces (route, alias, floating rule).

## Ownership
Owns every file in this folder. The list of internal names and the network subnets are owned by ../catalog (`services.yaml`, `networks.yaml`). Prod → prod filtering is owned by ../proxmox (`firewall.tofu`). Inherits all parent rules and adds the ones below.

## Local Contracts
- Run from this folder: `tofu init`, `tofu plan`, `tofu apply`. No tfvars file is needed.
- Provider: `browningluke/opnsense`, pinned to an exact version in `main.tofu`. TLS verification stays on (the OPNsense certificate is valid).
- State key: `tf-state/opnsense.tfstate`.
- Secrets: all in `.envrc`: B2 `AWS_*`, `OPNSENSE_URI`, `OPNSENSE_API_KEY`, `OPNSENSE_API_SECRET`, `TF_VAR_pbkdf2_passphrase`.
- DNS model: each catalog `hosts` entry becomes a host override (A record). Each `services` entry becomes a host alias on its serving host's override. Add, rename or remove internal names in `../catalog/services.yaml`, never by hand in OPNsense.
- Firewall model: filter rules live only in `firewall.tofu` (`local.rule_specs`), never by hand in the GUI. Interface IDs: `lan` LAN, `opt1` OPT1 (Proxmox host), `opt2` DEV, `opt3` PROD. Net tokens: `<if>` = interface net, `<if>ip` = interface address, `(self)` = every firewall address. `interface = ""` makes a floating rule; `direction` defaults to `in`.
- Globe failover coupling: `local.globe_probe_ip` in `globe_probe.tofu` must equal `globe_probe_ip` in `../../ansible/install_globe_probe.yaml`. The `globe_captive` alias is type `external`: its entries belong to the globe-probe script (pfctl), never to OpenTofu or the GUI.
- Policy: "internet" means not in the `private_nets` alias (RFC1918). LAN and OPT1 may reach anything. DEV may reach the internet and PROD. PROD may reach only the internet. Both use only DNS/NTP on their own gateway. WAN, GLOBE and MGMT have no pass rules, so the default deny applies. Add prod → private-network exceptions to `local.prod_exceptions`; each may set `source` (default `any`) to limit it to one PROD host, using IPs from the catalog `hosts`. Current exception: `homepage-pve` (docker → pve TCP 443, the Homepage dashboard reading the Proxmox API).
- `seq` orders rules within an interface: DEV 100–149, PROD 200–252 (exceptions get 210+).
- Run applies from a LAN host: the anti-lockout rule lives only on LAN.
- Adopting entries created by hand in OPNsense: add the name to the catalog and its UUID to a temporary `imports.tofu`, then apply. Delete `imports.tofu` once its imports are applied.

## Verification
- `tofu validate`, and review `tofu plan` before any apply.
- After apply: `dig +short <name>.internal.joshquinto.com @192.168.1.1` returns the expected host IP.
- After a firewall apply, from docker (prod): internet and `dig @192.168.7.1` work; `nc -zv` to 192.168.1.1:443, 192.168.7.1:443, a DEV host and 192.168.3.15:8006 fail. From the dev VM: internet and SSH to prod work; LAN, OPT1 and the firewall GUI fail.

## Feature Map
- **Internal DNS** — Unbound host overrides and service aliases generated from the catalog. Start: `dns.tofu`. Files: `../catalog/services.yaml`.
- **Firewall rules** — inter-VLAN filter rules: LAN/OPT1 open, DEV → internet + PROD, PROD → internet only. Start: `firewall.tofu`. Files: `../catalog/networks.yaml`.
- **Globe captive-portal failover** — static route pinning the probe IP to `GLOBE_WAN`, the external `globe_captive` alias, and a floating rule blocking ICMP to it so dpinger fails GLOBE while Globe serves its top-up portal. The probe itself is deployed by ../../ansible. Start: `globe_probe.tofu`. Files: `firewall.tofu`, `../../ansible/install_globe_probe.yaml`.
- **State backend & encryption** — B2 S3 backend with AES-GCM state encryption. Start: `main.tofu`. Files: `variables.tofu`.

## Child DOX Index
- (none)
